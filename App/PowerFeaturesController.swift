import AppKit
import IOKit.ps
import ServiceManagement
import WakefulCore

/// Wires lid-closed mode and plug-in resume to the session.
@MainActor
final class PowerFeaturesController {
    private let defaults = UserDefaults.standard
    private var resume: PlugInResume?
    private var lidClosed: LidClosedMode?
    private var powerMonitor: PowerSourceMonitor?
    private var lidMonitor: LidMonitor?
    private var observers: [NSObjectProtocol] = []
    private var readinessTimer: Timer?
    private var agentWanted = false

    func start(session: Session) {
        let resume = PlugInResume(session: session) { [unowned self] in
            // The setting is disabled in Settings while "turn off on unplug" is off.
            defaults.bool(forKey: SettingsKey.resumeOnPlugIn) && defaults.bool(forKey: SettingsKey.deactivateOnBattery)
        }
        self.resume = resume
        if Hardware.hasLid { startLidClosedMode(session) }
        powerMonitor = PowerSourceMonitor { [weak self] onBattery in
            if resume.powerSourceChanged(onBattery: onBattery, now: .now) {
                Log.shared.info("Charger plugged in: session turned on again")
            }
            self?.updateLidClosed {
                $0.onBattery = onBattery
                $0.batteryPercent = Self.batteryPercent()
            }
            self?.reapplyLidClosed()
        }
    }

    private func startLidClosedMode(_ session: Session) {
        lidClosed = LidClosedMode()
        lidMonitor = LidMonitor { [weak self] in
            guard self?.lidClosed?.holding == true else { return }
            Log.shared.info("Lid closed during the hold: display sleep \(Clamshell.sleepDisplay() ? "requested" : "FAILED")")
        }
        session.observeHold { [weak self] holding in
            // The user may have changed Login Items since the last check.
            self?.updateLidClosed {
                $0.sessionHolding = holding
                $0.failsafeReady = FailsafeAgent.isReady
            }
        }
        readLidClosedSettings()
        updateLidClosed {
            $0.sessionHolding = session.isHoldingAssertion
            $0.onBattery = PowerSourceMonitor.isOnBattery
            $0.batteryPercent = Self.batteryPercent()
            $0.thermalState = ProcessInfo.processInfo.thermalState
            $0.externalDisplay = Clamshell.externalDisplayIsOn()
        }

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UserDefaults.didChangeNotification, object: defaults, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.readLidClosedSettings() }
        })
        observers.append(center.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateLidClosed { $0.thermalState = ProcessInfo.processInfo.thermalState } }
        })
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateLidClosed { $0.externalDisplay = Clamshell.externalDisplayIsOn() }
                self?.reapplyLidClosed()
            }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reapplyLidClosed() }
        })
        // Login Items can change at any time, and macOS sends no notice.
        readinessTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard self?.lidClosed?.policy.enabled == true else { return }
                self?.updateLidClosed { $0.failsafeReady = FailsafeAgent.isReady }
            }
        }
    }

    private func reapplyLidClosed() {
        lidClosed?.reapply()
        syncAgent()
    }

    /// The agent stays registered while the mode is on, and while a release is still waiting.
    private func syncAgent(enabling: Bool = false) {
        let wanted = enabling || lidClosed?.policy.enabled == true || defaults.bool(forKey: Clamshell.holdKey)
        guard wanted != agentWanted else { return }
        agentWanted = wanted
        FailsafeAgent.setRegistered(wanted)
    }

    private func readLidClosedSettings() {
        let enabled = defaults.bool(forKey: SettingsKey.lidClosedMode)
        // Register before the readiness check below.
        if enabled { syncAgent(enabling: true) }
        updateLidClosed {
            $0.enabled = enabled
            $0.failsafeReady = FailsafeAgent.isReady
            $0.allowOnBattery = defaults.bool(forKey: SettingsKey.lidClosedOnBattery)
            $0.minBattery = defaults.integer(forKey: SettingsKey.lidClosedMinBattery)
            $0.heatLimit = HeatLimit(rawValue: defaults.string(forKey: SettingsKey.lidClosedHeatLimit) ?? "") ?? DefaultSettings.lidClosedHeatLimit
        }
        // After the update, so a release happens before the agent goes away.
        syncAgent()
    }

    private func updateLidClosed(_ change: (inout LidClosedPolicy) -> Void) {
        guard let lidClosed, let result = lidClosed.update(change) else { return }
        let p = lidClosed.policy
        Log.shared.info("Lid-closed hold \(result.holding ? "on" : "off")\(result.ok ? "" : " FAILED") (enabled: \(p.enabled), fail-safe: \(p.failsafeReady), session: \(p.sessionHolding), external display: \(p.externalDisplay), battery: \(p.onBattery ? "\(p.batteryPercent.map(String.init) ?? "?")%" : "no"), thermal: \(p.thermalState.rawValue))")
    }

    private static func batteryPercent() -> Int? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            return current * 100 / max
        }
        return nil
    }
}

/// The agent that releases the lid-close switch when the app is not running (ADR 0001).
enum FailsafeAgent {
    static let plistName = "lid-failsafe.plist"

    /// "Enabled" is not enough: launchd stops starting an ad-hoc agent once its binary changes, and
    /// the status stays "enabled" (seen 2026-11-30). With a team signature, updates keep it working.
    static var isReady: Bool { isTeamSigned && SMAppService.agent(plistName: plistName).status == .enabled }

    static let isTeamSigned: Bool = {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess
        else { return false }
        return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] != nil
    }()

    static func setRegistered(_ registered: Bool) {
        let service = SMAppService.agent(plistName: plistName)
        do {
            if registered, service.status != .enabled { try service.register() }
            if !registered, service.status == .enabled { try service.unregister() }
            Log.shared.info("Fail-safe agent \(registered ? "register" : "unregister"): status \(service.status.rawValue)")
        } catch {
            Log.shared.error("Fail-safe agent \(registered ? "register" : "unregister"): \(error.localizedDescription)")
        }
    }
}

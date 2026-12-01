import Foundation
import Testing
@testable import WakefulCore

struct LidClosedPolicyTests {
    var policy: LidClosedPolicy = {
        var p = LidClosedPolicy()
        p.enabled = true
        p.failsafeReady = true
        p.sessionHolding = true
        return p
    }()

    @Test func holdsOnACWhileTheSessionHolds() {
        #expect(policy.allowsHold)
    }

    @Test mutating func needsTheSettingAndAHoldingSession() {
        policy.enabled = false
        #expect(!policy.allowsHold)
        policy.enabled = true
        policy.sessionHolding = false
        #expect(!policy.allowsHold, "a session that lets the Mac sleep while locked also releases the lid")
    }

    @Test mutating func batteryNeedsTheOptionAndEnoughCharge() {
        policy.onBattery = true
        policy.batteryPercent = 80
        #expect(!policy.allowsHold, "AC only by default")
        policy.allowOnBattery = true
        #expect(policy.allowsHold)
        policy.minBattery = 20
        policy.batteryPercent = 20
        #expect(policy.allowsHold, "the limit itself is allowed")
        policy.batteryPercent = 19
        #expect(!policy.allowsHold)
        policy.batteryPercent = nil
        #expect(!policy.allowsHold, "unknown charge on battery is not allowed")
    }

    @Test mutating func noHoldWithoutTheFailsafeAgent() {
        policy.failsafeReady = false
        #expect(!policy.allowsHold)
    }

    @Test mutating func externalDisplayLeavesItToMacOS() {
        policy.externalDisplay = true
        #expect(!policy.allowsHold)
    }

    @Test mutating func batteryLevelDoesNotMatterOnAC() {
        policy.batteryPercent = 5
        #expect(policy.allowsHold)
    }

    @Test mutating func heatLimits() {
        policy.thermalState = .fair
        #expect(policy.allowsHold)
        policy.thermalState = .serious
        #expect(!policy.allowsHold, "Hot stops at serious")
        policy.heatLimit = .critical
        #expect(policy.allowsHold)
        policy.thermalState = .critical
        #expect(!policy.allowsHold)
        policy.heatLimit = .never
        #expect(policy.allowsHold, "Never ignores heat")
    }
}

@MainActor
struct LidClosedModeTests {
    final class Calls { var values: [Bool] = [] }

    @Test func releasesAtStartAndCallsOnlyOnChanges() {
        let calls = Calls()
        let mode = LidClosedMode { calls.values.append($0); return true }
        #expect(calls.values == [false], "a crash may have left the switch on")
        mode.update { $0.enabled = true; $0.failsafeReady = true }
        let result = mode.update { $0.sessionHolding = true }
        #expect(result?.holding == true && result?.ok == true)
        #expect(mode.update { $0.thermalState = .fair } == nil)
        mode.update { $0.sessionHolding = false }
        #expect(calls.values == [false, true, false])
    }

    @Test func reapplyRepeatsTheCurrentState() {
        let calls = Calls()
        let mode = LidClosedMode { calls.values.append($0); return true }
        mode.reapply()
        mode.update { $0.enabled = true; $0.failsafeReady = true; $0.sessionHolding = true }
        mode.reapply()
        #expect(calls.values == [false, false, true, true])
        mode.update { $0.externalDisplay = true }
        mode.reapply()
        #expect(calls.values == [false, false, true, true, false, false], "retries a release a display put off")
    }
}

struct ClamshellReleaseTests {
    let defaults: UserDefaults = {
        let name = "WakefulCoreTests.clamshell.\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }()

    func release(externalDisplay: Bool = false, succeeds: Bool = true) -> (ok: Bool, calls: [Bool]) {
        var calls: [Bool] = []
        let ok = Clamshell.release(defaults, externalDisplay: externalDisplay) { calls.append($0); return succeeds }
        return (ok, calls)
    }

    @Test func leavesTheSwitchAloneWithoutOurHold() {
        #expect(release().calls.isEmpty)
    }

    @Test func anExternalDisplayPutsTheReleaseOffAndKeepsTheRecord() {
        defaults.set(true, forKey: Clamshell.holdKey)
        #expect(release(externalDisplay: true).calls.isEmpty)
        #expect(defaults.bool(forKey: Clamshell.holdKey))
        #expect(release().calls == [false])
        #expect(!defaults.bool(forKey: Clamshell.holdKey))
    }

    @Test func aFailedReleaseKeepsTheRecord() {
        defaults.set(true, forKey: Clamshell.holdKey)
        #expect(!release(succeeds: false).ok)
        #expect(defaults.bool(forKey: Clamshell.holdKey))
    }
}

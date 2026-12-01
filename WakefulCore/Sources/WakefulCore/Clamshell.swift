import CoreGraphics
import Foundation
import IOKit

/// The kernel's lid-close sleep switch (ADR 0001). No root. Not saved: a reboot clears it,
/// but the kernel keeps it after our process exits. powerd uses the same switch to keep a closed
/// Mac awake on an external display, so we touch it only to undo our own hold.
public enum Clamshell {
    /// `kPMSetClamshellSleepState` on the `IOPMrootDomain` user client.
    private static let setClamshellSleepState: UInt32 = 12
    /// Set while our hold may be on, so a later launch or the fail-safe agent knows to undo it.
    public static let holdKey = "lidClosedHoldSet"

    /// Turns the hold on and records it in `defaults`.
    @discardableResult
    public static func hold(_ defaults: UserDefaults) -> Bool {
        defaults.set(true, forKey: holdKey)
        return setSleepDisabled(true)
    }

    /// Undoes our hold, if we set one. With an external display, it leaves the switch alone, because
    /// clearing it there makes a closed Mac sleep at once. The record stays until the switch is
    /// really cleared, so the app and the fail-safe agent try again later.
    @discardableResult
    public static func release(_ defaults: UserDefaults) -> Bool {
        release(defaults, externalDisplay: externalDisplayIsOn(), setSleepDisabled: setSleepDisabled)
    }

    static func release(_ defaults: UserDefaults, externalDisplay: Bool, setSleepDisabled: (Bool) -> Bool) -> Bool {
        guard defaults.bool(forKey: holdKey), !externalDisplay else { return true }
        guard setSleepDisabled(false) else { return false }
        defaults.set(false, forKey: holdKey)
        return true
    }

    /// Counts a sleeping or mirrored display too: the "active" display list leaves those out.
    public static func externalDisplayIsOn() -> Bool {
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &displays, &count) == .success else { return false }
        return displays.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
    }

    /// With the lid closed and no external display, macOS leaves the built-in display on while our
    /// hold keeps the Mac awake. `IORequestIdle` on `IODisplayWrangler` returns success but does
    /// nothing on Apple silicon (seen 2026-11-25), so this runs `pmset displaysleepnow`, which works.
    @discardableResult
    public static func sleepDisplay() -> Bool {
        let pmset = Process()
        pmset.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        pmset.arguments = ["displaysleepnow"]
        guard (try? pmset.run()) != nil else { return false }
        pmset.waitUntilExit()
        return pmset.terminationStatus == 0
    }

    private static func setSleepDisabled(_ disabled: Bool) -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else { return false }
        defer { IOServiceClose(connection) }
        var input: UInt64 = disabled ? 1 : 0
        return IOConnectCallScalarMethod(connection, setClamshellSleepState, &input, 1, nil, nil) == KERN_SUCCESS
    }
}

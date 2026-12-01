import Foundation

/// Holds the lid-close sleep switch while the policy allows it.
@MainActor
public final class LidClosedMode {
    public private(set) var policy = LidClosedPolicy()
    public private(set) var holding = false
    private let setSleepDisabled: (Bool) -> Bool

    public init(setSleepDisabled: @escaping (Bool) -> Bool = { $0 ? Clamshell.hold(.standard) : Clamshell.release(.standard) }) {
        self.setSleepDisabled = setSleepDisabled
        // A crash may have left our hold on. Release does nothing if we did not set one.
        _ = setSleepDisabled(false)
    }

    /// Returns the call's result when the hold changed, nil when it did not.
    @discardableResult
    public func update(_ change: (inout LidClosedPolicy) -> Void) -> (holding: Bool, ok: Bool)? {
        change(&policy)
        let allows = policy.allowsHold
        guard allows != holding else { return nil }
        holding = allows
        return (allows, setSleepDisabled(allows))
    }

    /// powerd shares the switch and may clear it on wake, power and display changes. While not
    /// holding, this retries a release that an external display put off.
    public func reapply() {
        _ = setSleepDisabled(holding)
    }
}

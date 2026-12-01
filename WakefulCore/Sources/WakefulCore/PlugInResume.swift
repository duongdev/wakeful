/// Turns a session on again when the charger is plugged back in, if unplugging ended it.
/// A timed session keeps its end time, so one that would have ended by now stays off.
@MainActor
public final class PlugInResume {
    private let session: Session
    private let isEnabled: () -> Bool
    private var pending: EndedSession?

    public init(session: Session, isEnabled: @escaping () -> Bool) {
        self.session = session
        self.isEnabled = isEnabled
        // Any later end replaces it, and a session that is on blocks the resume.
        session.observeEnd { [weak self] ended in
            self?.pending = ended.reason == .switchedToBattery ? ended : nil
        }
    }

    /// Returns true when it turned the session on.
    @discardableResult
    public func powerSourceChanged(onBattery: Bool, now: ContinuousClock.Instant) -> Bool {
        guard !onBattery, let ended = pending else { return false }
        pending = nil
        guard isEnabled(), !session.isActive else { return false }
        let duration: SessionDuration
        if let endsAt = ended.endsAt {
            guard endsAt > now else { return false }
            let left = now.duration(to: endsAt).components
            duration = .seconds(Double(left.seconds) + Double(left.attoseconds) / 1e18)
        } else {
            duration = .indefinite
        }
        session.activate(duration, now: now, keepDisplayAwake: ended.keepDisplayAwake)
        return true
    }
}

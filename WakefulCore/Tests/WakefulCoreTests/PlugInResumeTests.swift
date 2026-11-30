import Testing
@testable import WakefulCore

@MainActor
final class ResumeAssertion: AssertionHolding {
    func set(_ kind: AssertionKind?) {}
}

@MainActor
struct PlugInResumeTests {
    let t0 = ContinuousClock.now
    let session = Session(assertion: ResumeAssertion(), deactivateOnBattery: true)
    var enabled = true

    func makeResume() -> PlugInResume {
        let enabled = enabled
        return PlugInResume(session: session) { enabled }
    }

    func unplug() { session.powerSourceChanged(onBattery: true) }
    func at(_ seconds: Double) -> ContinuousClock.Instant { t0.advanced(by: .seconds(seconds)) }

    @Test func timedSessionResumesWithTimeLeft() {
        let resume = makeResume()
        session.activate(.hours(1), now: t0)
        unplug()
        #expect(!session.isActive)
        #expect(resume.powerSourceChanged(onBattery: false, now: at(600)))
        #expect(session.isActive)
        #expect(session.endsAt == at(3600), "keeps the original end time")
    }

    @Test func sessionThatWouldHaveEndedStaysOff() {
        let resume = makeResume()
        session.activate(.minutes(10), now: t0)
        unplug()
        #expect(!resume.powerSourceChanged(onBattery: false, now: at(600)))
        #expect(!session.isActive)
    }

    @Test func indefiniteSessionResumesIndefinite() {
        let resume = makeResume()
        session.activate(.indefinite, now: t0)
        unplug()
        resume.powerSourceChanged(onBattery: false, now: at(100_000))
        #expect(session.isActive)
        #expect(session.endsAt == nil)
    }

    @Test func displayChoiceComesBack() {
        let resume = makeResume()
        session.keepDisplayAwake = true
        session.activate(.indefinite, now: t0, keepDisplayAwake: false)
        unplug()
        resume.powerSourceChanged(onBattery: false, now: at(1))
        #expect(!session.keepsDisplayAwake)
    }

    @Test func resumesOnlyOnce() {
        let resume = makeResume()
        session.activate(.indefinite, now: t0)
        unplug()
        resume.powerSourceChanged(onBattery: false, now: at(1))
        session.deactivate()
        resume.powerSourceChanged(onBattery: false, now: at(2))
        #expect(!session.isActive)
    }

    @Test func startingASessionOnBatteryCancelsTheResume() {
        let resume = makeResume()
        session.activate(.indefinite, now: t0)
        unplug()
        session.activate(.minutes(5), now: at(1))
        session.deactivate()
        resume.powerSourceChanged(onBattery: false, now: at(2))
        #expect(!session.isActive, "the user's own on and off wins")
    }

    @Test func userTurningOffDoesNotResume() {
        let resume = makeResume()
        session.activate(.indefinite, now: t0)
        session.deactivate()
        resume.powerSourceChanged(onBattery: false, now: at(1))
        #expect(!session.isActive)
    }

    @Test mutating func settingOffDoesNotResume() {
        enabled = false
        let resume = makeResume()
        session.activate(.indefinite, now: t0)
        unplug()
        resume.powerSourceChanged(onBattery: false, now: at(1))
        #expect(!session.isActive)
    }

    @Test func plugInWithSettingOffUsesUpTheResume() {
        var enabled = false
        let resume = PlugInResume(session: session) { enabled }
        session.activate(.indefinite, now: t0)
        unplug()
        resume.powerSourceChanged(onBattery: false, now: at(1))
        enabled = true
        resume.powerSourceChanged(onBattery: false, now: at(2))
        #expect(!session.isActive, "a later AC update does not bring back an old session")
    }

    @Test func batteryChangesDoNothing() {
        let resume = makeResume()
        session.activate(.indefinite, now: t0)
        unplug()
        resume.powerSourceChanged(onBattery: true, now: at(1))
        #expect(!session.isActive)
        resume.powerSourceChanged(onBattery: false, now: at(2))
        #expect(session.isActive, "the battery update did not use up the resume")
    }
}

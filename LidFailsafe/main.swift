import AppKit
import WakefulCore

// Releases the lid-close switch when Wakeful stops running (ADR 0001).
// Lives in Wakeful.app/Contents/Helpers; launchd keeps it running.
let app = Bundle.main.executableURL.flatMap { Bundle(url: $0.resolvingSymlinksInPath()
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()) }
guard let bundleID = app?.bundleIdentifier else { fatalError("Not inside Wakeful.app") }

func isRunning() -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

// While the app is not running, undo a hold it left behind. With an external display attached,
// the release waits, and a later check does it. Without a recorded hold, nothing is touched.
// ponytail: polls every 5 s; a closed Mac may stay awake up to 5 s after a crash.
Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
    guard !isRunning(), let defaults = UserDefaults(suiteName: bundleID), defaults.bool(forKey: Clamshell.holdKey) else { return }
    let ok = Clamshell.release(defaults)
    if !defaults.bool(forKey: Clamshell.holdKey) || !ok {
        Log.shared.info("Fail-safe agent: \(bundleID) is not running; released lid-close switch: \(ok)")
    }
}.fire()
RunLoop.main.run()

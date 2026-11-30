# Lid-closed mode uses the kernel clamshell call, not `pmset disablesleep`

No power assertion stops lid-close sleep: the kernel's lid rule (`IOPMrootDomain::shouldSleepOnClamshellClosed()`) does not look at assertions. Of the two ways left, we use selector 12 (`kPMSetClamshellSleepState`) on the `IOPMrootDomain` user client. We do not use `pmset disablesleep` (`kIOPMSleepDisabledKey`). The clamshell call needs no root and is kernel-only state that a reboot clears. `SleepDisabled` needs root, is one global flag (`-c`/`-b` are ignored), survives reboots, and also blocks low-battery sleep. Verified on Apple Silicon, macOS 27: with the lid closed and `SleepDisabled = 0`, the Mac stayed awake and `AppleClamshellCausesSleep` was `No`.

## Consequences

- The app cannot be sandboxed, because the call opens `IOPMrootDomain`.
- The kernel does not clear the bit when our process exits. A fail-safe agent (`wakeful-lid-failsafe`, in `Contents/Helpers`, registered with `SMAppService` when the setting is turned on) checks every 5 s and releases a hold that is left while the app is not running. The app also releases it at launch.
- powerd shares the same bit (`kClamshellSleepDisablePowerd`): it sets it to keep a closed Mac awake on an external display. Clearing it there makes the Mac sleep at once (seen 2026-11-16). So we release only a hold we set (the `lidClosedHoldSet` default records it), never while an external display is on, and we do not hold at all while one is attached, because macOS already keeps the Mac awake. A release that a display puts off stays recorded: the app tries again on display, power and wake changes, the agent tries on each check, and the agent stays registered until it is done. Sleeping and mirrored displays count too (the online display list).
- powerd may also overwrite the bit. The app sets it again after wake, power-source changes and display changes.
- The app holds the switch only when the agent can run: its status is enabled and the app has a team signature. The app checks this again every 5 s, because Login Items can change at any time. In an ad-hoc build, a first registration works, but after the binary changes launchd fails to start the agent (`EX_CONFIG`) while the status stays enabled (seen 2026-11-30). For a team-signed agent, launchd checks the team and signing identifier, not the code hash, so updates keep it working.
- Lid-closed mode follows the power policy: on AC, or also on battery above a level the user picks; below a heat level the user picks (`.serious` or `.critical`, or `.never` to ignore heat; macOS's own thermal protection still applies); only while the session holds its power assertion. When the policy no longer allows it, the app sends `0`, and the kernel sleeps right away if the lid is closed.
- With the hold on and no external display, macOS leaves the built-in display on when the lid closes. The app watches `kIOPMMessageClamshellStateChange` on `IOPMrootDomain` and, while it holds, runs `pmset displaysleepnow` (no root). Setting `IORequestIdle` on `IODisplayWrangler` directly returns success but does nothing on Apple silicon (seen 2026-11-25). Opening the lid wakes the display. Verified 2026-11-25: the display turned off at lid close.
- Verified with the lid closed and no external display (2026-11-16): control sleeps; hold on AC stays awake; unplug while closed sleeps within 5 s; hold on battery stays awake; after a force quit the agent releases within 1 s and the Mac sleeps.

## Considered options

- `pmset disablesleep` through a root helper: rejected because it needs root, persists after a crash, and can drain the battery to zero.
- An assertion with `AppliesOnLidClose`: rejected because it needs the private entitlement `com.apple.private.iokit.assertonlidclose`.

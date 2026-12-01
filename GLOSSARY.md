# Keep-awake

A macOS menu bar app that stops the Mac from sleeping while the user wants it to, including with the lid closed.

## Language

**Active**:
The state where the app is keeping the Mac awake. There is one active state; every control (menu, hotkey, URL scheme, intents, CLI) changes it.
_Avoid_: enabled, on, running

**Session**:
One period of being active, from activation until deactivation or until its duration ends.
_Avoid_: coffee session, run

**Duration**:
How long a session lasts: a preset, a custom length, the time until an end time ("until 18:00"), or indefinite. An end time is turned into a length when the session starts.
_Avoid_: timeout, timer length

**Display sleep**:
Whether the display may turn off while the Mac stays awake during a session.

**Lock behavior**:
What a session does while the screen is locked: keep awake, let the display sleep, or let the Mac sleep. The session keeps running in all three.
_Avoid_: pause while locked, lock mode

**Lid-closed mode**:
A setting that keeps the Mac awake with the lid closed and no external display, during a session, when the power policy allows it. With an external display, macOS keeps the Mac awake by itself, so lid-closed mode does nothing.
_Avoid_: clamshell mode, closed-display mode

**Clamshell hold**:
The kernel flag the app sets (selector 12, `kPMSetClamshellSleepState`) to implement lid-closed mode.
_Avoid_: disablesleep, SleepDisabled (a different system setting the app does not use)

**Power policy**:
The rules that decide whether a session and lid-closed mode may continue, based on power source, battery level and heat.
_Avoid_: battery mode, power settings

**Plug-in resume**:
A setting: when unplugging ended a session, plugging the charger in again turns it back on with its original end time. A timed session that would have ended by now stays off.
_Avoid_: auto re-activate, reconnect

**Fail-safe agent**:
A small background agent (`wakeful-lid-failsafe`) that releases the clamshell hold when the app is not running.
_Avoid_: watchdog, helper daemon

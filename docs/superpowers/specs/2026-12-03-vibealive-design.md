# VibeAlive — Design

## Why
Keep a MacBook (and Claude Code running on it) awake with the **lid closed on battery**:
1. While carrying it a short distance between places.
2. During a power outage (up to ~6 h) until mains power returns, possibly unattended.

## Goals
- Menu bar app: one-click toggle "Stay awake (lid closed)".
- Works on battery with lid closed, no external display.
- **Auto-on when charger is unplugged** (optional setting, default on).
- **Auto-off at low battery** (default 10%, adjustable) so the Mac can sleep safely and never dies mid-task.
- **Auto-off when charger is plugged back in** only if it was auto-enabled (manual "on" stays on).
- Optional timer (e.g. 30 min / 1 h / 2 h / until off).
- Always restore normal sleep when the app quits.

## Non-goals
- No App Store / notarized distribution; personal use on this Mac only.
- No external-display / clamshell-mode management, no scheduling UI beyond the timer.

## Anti-goals
- Leaving the Mac permanently unable to sleep after a crash or quit.
- Prompting for a password during normal use (breaks the unattended outage case).

## Constraints
- macOS ignores ordinary power assertions (`caffeinate`, IOPMAssertion) on lid-close on battery. Only `pmset -a disablesleep 1` works, which needs root.
- Note: this Mac currently already has `SleepDisabled 1` set (from something else). The app reads the real state on launch and shows it.

## Approaches
- **A. Menu bar app + one-time sudoers rule (chosen).** One admin prompt at setup installs `/etc/sudoers.d/vibealive` allowing only `pmset -a disablesleep 0|1` without a password. Everything else is automatic.
- B. Password prompt every toggle — rejected: auto-on / low-battery cut-off can't run unattended.
- C. SMAppService privileged daemon — rejected: needs paid Developer ID signing; overkill for a personal tool.

## Design
- Swift + SwiftUI `MenuBarExtra`, built with Swift Package Manager into a `.app` bundle via a build script; `LSUIElement` (no Dock icon).
- `PowerController`: runs `sudo -n /usr/bin/pmset -a disablesleep N`; reads state from `pmset -g`. Also holds an IOPMAssertion of type `PreventUserIdleSystemSleep` (system only, **not** display) while active, so lid-open idle sleep is covered too.
- **Display stays off**: the app never prevents display sleep. Lid closed → internal display is off; lid open → display dims/sleeps on its normal schedule. Only the system keeps running.
- `BatteryMonitor`: IOKit power-source notifications (`IOPSNotificationCreateRunLoopSource`) for AC/battery changes and percentage.
- Rules engine: auto-on on unplug, auto-off at threshold, auto-off on replug if auto-enabled, timer expiry.
- Safety: restore `disablesleep 0` on quit / SIGTERM; on launch, if the app finds `SleepDisabled 1` left over from its own previous run (marker in UserDefaults), reset it.
- Setup: if passwordless sudo is not installed, menu shows "Set up (one-time)", which uses an AppleScript admin prompt to write and `visudo -c`-validate the sudoers file. Also an "Uninstall helper" item.
- Menu icon reflects state (e.g. filled cup = awake, empty = normal); menu shows battery %, current mode, and why it's on (manual / auto / timer).
- Optional "Start at login" via `SMAppService.mainApp`.

## Left to the builder
Icon choice, exact menu wording, timer presets.

# VibeAlive Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A macOS menu bar app that keeps the Mac running with the lid closed on battery, with auto-on at unplug, auto-off at low battery / replug / timer, and guaranteed restore of normal sleep.

**Architecture:** SwiftPM package. `VibeAliveCore` (library) holds all decision logic as pure, unit-tested code: pmset output parsing, the rules state machine, sudoers content, crash-recovery policy, and a `PowerController` behind a `CommandRunner` protocol. `VibeAlive` (executable) is a thin SwiftUI `MenuBarExtra` shell wiring IOKit battery notifications, a 30 s tick timer, an IOPMAssertion and the controller. A shell script wraps the binary into `VibeAlive.app`.

**Tech Stack:** Swift 6.4, SwiftUI `MenuBarExtra`, IOKit (`IOPSNotificationCreateRunLoopSource`, `IOPMAssertionCreateWithName`), ServiceManagement (`SMAppService.mainApp`), Swift Testing (`import Testing`), `swift test`.

**Spec:** `docs/superpowers/specs/2026-12-03-vibealive-design.md`

## Global Constraints

- macOS 14+ deployment target (`.macOS(.v14)`); built and run on this Mac only, unsigned/ad-hoc signed.
- Only command run as root: `/usr/bin/pmset -a disablesleep 0` and `/usr/bin/pmset -a disablesleep 1`, via `sudo -n`.
- Sudoers file path: `/etc/sudoers.d/vibealive`, mode 0440, validated with `visudo -cf` before install.
- Never prevent display sleep; assertion type is `kIOPMAssertPreventUserIdleSystemSleep` only.
- Default low-battery threshold: 10 %. Default auto-on-at-unplug: on.
- Timer presets: 30 min, 1 h, 2 h.
- `LSUIElement = true` (no Dock icon).
- No git repo exists; do not commit unless the user asks.

## Review Focus

1. Percent notifications arrive repeatedly while on battery — auto-on must fire only on the AC→battery **transition**, never re-enable after the user turned it off. (Task 2 test `percentChangeDoesNotReEnable`)
2. User manually enables at/below threshold on battery — expected: refused with a message, not on-then-off flapping. (Task 2 test `manualOnBelowThresholdRefused`)
3. Charger reconnected after a **manual** enable — stays on; only auto-enabled turns off. (Task 2 test `replugKeepsManual`)
4. Low battery while **on AC** (charging from 5 %) — no cut-off. (Task 2 test `noCutoffOnAC`)
5. Launch with `SleepDisabled 1` that VibeAlive did **not** set (e.g. Amphetamine, manual pmset, as on this Mac today) — do not reset it; only reset when our own marker says we left it on. (Task 3 test `foreignSleepDisabledLeftAlone`)

---

### Task 1: Package skeleton + pmset parsing

**Files:**
- Create: `Package.swift`, `Sources/VibeAliveCore/PmsetParser.swift`, `Sources/VibeAlive/main.swift` (placeholder `print("VibeAlive")`), `Tests/VibeAliveCoreTests/PmsetParserTests.swift`, `.gitignore` (`.build/`, `build/`)

**Interfaces:**
- Produces: `public func parseSleepDisabled(_ pmsetGOutput: String) -> Bool?` — reads the `SleepDisabled` line of `pmset -g`; `nil` if absent.

- [ ] **Step 1: Write failing tests**

```swift
@Test func parsesEnabled()  { #expect(parseSleepDisabled("System-wide power settings:\n SleepDisabled\t\t1\nCurrently in use:\n sleep 1") == true) }
@Test func parsesDisabled() { #expect(parseSleepDisabled(" SleepDisabled\t\t0\n") == false) }
@Test func missingLine()    { #expect(parseSleepDisabled("Currently in use:\n sleep 1") == nil) }
```

- [ ] **Step 2:** `swift test` → FAIL (symbol missing).
- [ ] **Step 3:** Implement. `Package.swift`: library `VibeAliveCore`, executable `VibeAlive` depending on it, test target `VibeAliveCoreTests`; platform `.macOS(.v14)`.
- [ ] **Step 4:** `swift test` → 3 passed.

---

### Task 2: Rules engine (pure state machine)

**Files:**
- Create: `Sources/VibeAliveCore/Rules.swift`, `Tests/VibeAliveCoreTests/RulesTests.swift`

**Interfaces:**
- Produces:

```swift
public enum ActivationReason: Equatable, Sendable { case manual, autoUnplug, timer(until: Date) }
public struct PowerSnapshot: Equatable, Sendable { public var onAC: Bool; public var percent: Int }
public struct RuleSettings: Equatable, Sendable { public var autoOnUnplug = true; public var lowBatteryThreshold = 10 }
public enum RuleEvent: Sendable {
    case userOn, userOff, userTimer(TimeInterval, now: Date)
    case power(PowerSnapshot), tick(now: Date)
}
public struct RuleState: Equatable, Sendable {
    public var reason: ActivationReason?      // nil = inactive
    public var lastPower: PowerSnapshot?
    public var message: String?               // user-visible note for the last change
    public var isActive: Bool { reason != nil }
}
public func reduce(_ s: RuleState, _ e: RuleEvent, _ settings: RuleSettings) -> RuleState
```

Rules (in order):
- `userOn` / `userTimer`: if `lastPower` is on battery and `percent <= threshold` → stay inactive, `message = "Battery too low (N%)"`. Else set reason `.manual` / `.timer(until: now+d)`.
- `userOff`: reason = nil.
- `power(p)`: if previous `lastPower?.onAC == true` and `!p.onAC` and `autoOnUnplug` and inactive and `p.percent > threshold` → `.autoUnplug`. If `p.onAC` and reason == `.autoUnplug` → nil. If `!p.onAC` and active and `p.percent <= threshold` → nil, `message = "Turned off at N% battery"`. Always store `lastPower = p`. First-ever `power` event (lastPower nil) never auto-enables.
- `tick(now)`: if reason is `.timer(until)` and `now >= until` → nil.

- [ ] **Step 1: Write failing tests** (`ac = PowerSnapshot(onAC: true, percent: 80)`, `bat(n) = PowerSnapshot(onAC: false, percent: n)`, default settings):

```swift
@Test func unplugAutoEnables()            // power(ac) → power(bat(80)) ⇒ reason == .autoUnplug
@Test func replugDisablesAuto()           // …then power(ac) ⇒ reason == nil
@Test func replugKeepsManual()            // power(ac), userOn, power(bat(80)), power(ac) ⇒ reason == .manual
@Test func lowBatteryCutsOff()            // active on bat, power(bat(10)) ⇒ nil, message contains "10%"
@Test func noCutoffOnAC()                 // userOn, power(PowerSnapshot(onAC: true, percent: 5)) ⇒ .manual
@Test func percentChangeDoesNotReEnable() // ac → bat(80) (auto) → userOff → bat(79) → bat(78) ⇒ nil
@Test func manualOnBelowThresholdRefused()// power(bat(8)), userOn ⇒ nil, message contains "8%"
@Test func autoOffWhenSettingDisabled()   // settings.autoOnUnplug=false: ac → bat(80) ⇒ nil
@Test func unplugBelowThresholdNoAuto()   // ac → bat(9) ⇒ nil
@Test func timerExpires()                 // userTimer(1800, now: t0); tick(t0+1799) ⇒ active; tick(t0+1800) ⇒ nil
@Test func firstPowerEventNeverEnables()  // fresh state, power(bat(80)) ⇒ nil
```

- [ ] **Step 2:** `swift test` → FAIL.
- [ ] **Step 3:** Implement `reduce` in `Rules.swift`.
- [ ] **Step 4:** `swift test` → all pass.

---

### Task 3: PowerController, sudoers content, recovery policy

**Files:**
- Create: `Sources/VibeAliveCore/CommandRunner.swift`, `Sources/VibeAliveCore/PowerController.swift`, `Sources/VibeAliveCore/Sudoers.swift`, `Sources/VibeAliveCore/Recovery.swift`, `Tests/VibeAliveCoreTests/PowerControllerTests.swift`

**Interfaces:**
- Consumes: `parseSleepDisabled` (Task 1).
- Produces:

```swift
public struct CommandResult: Sendable { public var status: Int32; public var stdout: String; public var stderr: String }
public protocol CommandRunner: Sendable { func run(_ path: String, _ args: [String]) -> CommandResult }
public struct ProcessRunner: CommandRunner { public init() }   // Foundation.Process

public enum PowerError: Error, Equatable { case helperMissing, commandFailed(String) }
public struct PowerController: Sendable {
    public init(runner: CommandRunner)
    public func isHelperInstalled() -> Bool          // sudo -n -l /usr/bin/pmset -a disablesleep 1 → status 0
    public func readSleepDisabled() -> Bool?         // /usr/bin/pmset -g → parseSleepDisabled
    public func setSleepDisabled(_ on: Bool) throws(PowerError)  // /usr/bin/sudo -n /usr/bin/pmset -a disablesleep 0|1; non-zero + "password" in stderr ⇒ .helperMissing
}

public func sudoersContent(user: String) -> String
// exactly: "\(user) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1\n"
public func installScript(user: String, tempPath: String) -> String
// shell: write content to tempPath, `/usr/sbin/visudo -cf tempPath` && install -m 0440 -o root -g wheel tempPath /etc/sudoers.d/vibealive
public let uninstallScript = "/bin/rm -f /etc/sudoers.d/vibealive"

public func shouldResetOnLaunch(sleepDisabled: Bool?, markerSet: Bool) -> Bool  // true only if both true
```

- [ ] **Step 1: Write failing tests** with a `FakeRunner` recording calls and returning canned results:

```swift
@Test func setOnRunsExactCommand()     // calls == [("/usr/bin/sudo", ["-n","/usr/bin/pmset","-a","disablesleep","1"])]
@Test func setMapsPasswordError()      // status 1, stderr "sudo: a password is required" ⇒ throws .helperMissing
@Test func helperInstalledChecksSudoL()// status 0 ⇒ true; status 1 ⇒ false
@Test func sudoersExact()              // sudoersContent(user: "alice") == "alice ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1\n"
@Test func installScriptValidates()    // contains "visudo -cf" before "/etc/sudoers.d/vibealive", and "0440"
@Test func resetsOwnLeftover()         // shouldResetOnLaunch(true, true) == true
@Test func foreignSleepDisabledLeftAlone() // shouldResetOnLaunch(true, false) == false
```

- [ ] **Step 2:** `swift test` → FAIL.
- [ ] **Step 3:** Implement the four files. In `installScript`, a username not matching `^[a-zA-Z0-9._-]+$` yields the script `"exit 1"`. Add test `installScriptRejectsBadUser`: `installScript(user: "a b;rm", tempPath: "/tmp/x") == "exit 1"`.
- [ ] **Step 4:** `swift test` → all pass.

---

### Task 4: Menu bar app shell + .app bundle

**Files:**
- Delete: `Sources/VibeAlive/main.swift`
- Create: `Sources/VibeAlive/VibeAliveApp.swift`, `Sources/VibeAlive/AppModel.swift`, `Sources/VibeAlive/BatteryMonitor.swift`, `Sources/VibeAlive/SleepAssertion.swift`, `Resources/Info.plist`, `scripts/build-app.sh`, `README.md`

**Interfaces:**
- Consumes: everything from Tasks 1–3.
- Produces (internal):
  - `final class BatteryMonitor { init(onChange: @escaping (PowerSnapshot) -> Void); func current() -> PowerSnapshot }` — `IOPSCopyPowerSourcesInfo` / `IOPSGetProvidingPowerSourceType` (`kIOPMACPowerKey`) / `kIOPSCurrentCapacityKey`; run-loop source from `IOPSNotificationCreateRunLoopSource`.
  - `final class SleepAssertion { func hold(); func release() }` — `kIOPMAssertPreventUserIdleSystemSleep`, name "VibeAlive keeping Mac awake".
  - `@MainActor @Observable final class AppModel` — owns `RuleState`, `RuleSettings` (persisted in `UserDefaults`: `autoOnUnplug`, `lowBatteryThreshold`), `PowerController(runner: ProcessRunner())`, monitor, 30 s `Timer` sending `.tick`. `func send(_ e: RuleEvent)` runs `reduce`; when `isActive` changes, calls `setSleepDisabled`, holds/releases assertion, sets/clears `UserDefaults` bool `vibealive.leftSleepDisabled`. If `setSleepDisabled` throws, revert state to inactive and set `message`. `func installHelper()` / `uninstallHelper()` run `installScript`/`uninstallScript` via `NSAppleScript` `do shell script … with administrator privileges`.
- Launch: if `shouldResetOnLaunch(readSleepDisabled(), marker)` → `setSleepDisabled(false)`, clear marker. Seed `lastPower` with `power(monitor.current())`.
- Quit: `NSApplication.willTerminateNotification` and `SIGTERM`/`SIGINT` via `DispatchSource.makeSignalSource` → `setSleepDisabled(false)` if active, clear marker, then exit.

Menu (`MenuBarExtra`, `.menu` style), icon `cup.and.saucer.fill` when active, `cup.and.saucer` when not:
```
Awake: ON (auto – unplugged) | OFF          ← status line, reason
Battery 85% · on battery
[message, if any]
─────
Keep awake now            (toggle → userOn/userOff)
Keep awake for ▸ 30 min / 1 hour / 2 hours
─────
☑ Turn on when charger unplugged
Turn off at battery ▸ 5% / 10% / 15% / 20%
☐ Start at login          (SMAppService.mainApp)
─────
Set up (one-time)…        (only when !isHelperInstalled)
Remove helper…
Quit VibeAlive
```
If `readSleepDisabled() == true` while inactive, status line reads "Sleep already disabled by another tool".

- [ ] **Step 1:** Implement the files above. `scripts/build-app.sh`: `swift build -c release`, assemble `build/VibeAlive.app/Contents/{MacOS,Info.plist}`, `codesign -s - --force build/VibeAlive.app`. Info.plist: `CFBundleIdentifier` `com.local.vibealive`, `LSUIElement` true, `LSMinimumSystemVersion` 14.0.
- [ ] **Step 2:** `swift test` → still all pass; `./scripts/build-app.sh` → exit 0, `build/VibeAlive.app` exists.
- [ ] **Step 3: Manual verification** (user present):
  1. `open build/VibeAlive.app` → icon in menu bar, no Dock icon.
  2. Set up (one-time) → one password prompt; `sudo -n -l /usr/bin/pmset -a disablesleep 1` exits 0.
  3. Keep awake now → `pmset -g | grep SleepDisabled` shows 1; off → 0.
  4. Plug charger, unplug → turns on (auto); replug → off.
  5. Quit while on → `SleepDisabled 0`. `kill -9` while on, relaunch → reset to 0.
  6. Close lid on battery ~2 min with `caffeinate`-free shell running `while true; do date >> /tmp/va.log; sleep 10; done` → log has no gap; screen dark.
- [ ] **Step 4:** README: build, setup, what the helper permits, how to uninstall.

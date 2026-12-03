import Foundation
import Testing
@testable import VibeAliveCore

/// Simulates pmset/sudo with a real SleepDisabled value.
final class FakeMac: CommandRunner, @unchecked Sendable {
    var sleepDisabled: Bool
    var sudoWorks = true
    var calls: [[String]] = []
    init(sleepDisabled: Bool) { self.sleepDisabled = sleepDisabled }
    func run(_ path: String, _ args: [String]) -> CommandResult {
        calls.append(args)
        if path == "/usr/bin/pmset", args == ["-g"] {
            return CommandResult(status: 0, stdout: " SleepDisabled\t\t\(sleepDisabled ? 1 : 0)\n", stderr: "")
        }
        guard sudoWorks else { return CommandResult(status: 1, stdout: "", stderr: "sudo: a password is required") }
        if args.last == "1" { sleepDisabled = true } else if args.last == "0" { sleepDisabled = false }
        return CommandResult(status: 0, stdout: "", stderr: "")
    }
}

final class MemoryMarker: MarkerStore { var leftSleepDisabled = false }

// Finding 1: never reset a SleepDisabled=1 that another tool set.
@Test func foreignSettingSurvivesOnOff() throws {
    let mac = FakeMac(sleepDisabled: true), marker = MemoryMarker()
    let sw = SleepSwitch(controller: PowerController(runner: mac), marker: marker)
    try sw.activate()
    #expect(!marker.leftSleepDisabled)
    try sw.deactivate()
    #expect(mac.sleepDisabled == true)
}

@Test func ownSettingRestored() throws {
    let mac = FakeMac(sleepDisabled: false), marker = MemoryMarker()
    let sw = SleepSwitch(controller: PowerController(runner: mac), marker: marker)
    try sw.activate()
    #expect(mac.sleepDisabled && marker.leftSleepDisabled && sw.owns)
    try sw.deactivate()
    #expect(!mac.sleepDisabled && !marker.leftSleepDisabled && !sw.owns)
}

@Test func failedActivateClearsMarker() {
    let mac = FakeMac(sleepDisabled: false), marker = MemoryMarker()
    mac.sudoWorks = false
    let sw = SleepSwitch(controller: PowerController(runner: mac), marker: marker)
    #expect(throws: PowerError.helperMissing) { try sw.activate() }
    #expect(!marker.leftSleepDisabled && !sw.owns)
}

// Finding 2: keep the crash marker until the reset actually succeeds.
@Test func recoveryKeepsMarkerWhenResetFails() {
    let mac = FakeMac(sleepDisabled: true), marker = MemoryMarker()
    marker.leftSleepDisabled = true
    mac.sudoWorks = false
    SleepSwitch(controller: PowerController(runner: mac), marker: marker).recoverOnLaunch()
    #expect(marker.leftSleepDisabled)
    #expect(mac.sleepDisabled)
}

@Test func recoveryResetsOwnLeftover() {
    let mac = FakeMac(sleepDisabled: true), marker = MemoryMarker()
    marker.leftSleepDisabled = true
    SleepSwitch(controller: PowerController(runner: mac), marker: marker).recoverOnLaunch()
    #expect(!marker.leftSleepDisabled && !mac.sleepDisabled)
}

@Test func recoveryClearsMarkerWhenAlreadyOff() {
    let mac = FakeMac(sleepDisabled: false), marker = MemoryMarker()
    marker.leftSleepDisabled = true
    SleepSwitch(controller: PowerController(runner: mac), marker: marker).recoverOnLaunch()
    #expect(!marker.leftSleepDisabled)
}

// Finding 3: a failed restore must not read as OFF.
@Test func statusWarnsWhenRestoreFailed() {
    let s = statusText(reason: nil, restoreFailed: true, foreignDisabled: false)
    #expect(s.contains("could not restore"))
    #expect(statusText(reason: nil, restoreFailed: false, foreignDisabled: false) == "Awake: OFF")
    #expect(statusText(reason: nil, restoreFailed: false, foreignDisabled: true) == "Sleep already disabled by another tool")
    #expect(statusText(reason: .autoUnplug, restoreFailed: false, foreignDisabled: false) == "Awake: ON (auto – unplugged)")
}

// Finding 4: the root script must not trust a user-writable temp file.
@Test func installScriptUsesRootOwnedTemp() throws {
    let s = installScript(user: "alice")
    #expect(s.contains("mktemp /etc/sudoers.d/.vibealive."))
    #expect(!s.contains("/var/folders"))
    #expect(!s.contains("/tmp"))
    let visudo = try #require(s.range(of: "visudo -cf"))
    let mv = try #require(s.range(of: "mv -f"))
    #expect(visudo.lowerBound < mv.lowerBound)
    #expect(s.contains("0440"))
}

// Declined-to-judge → fixed: a power change seen during a background/dark wake must not auto-enable.
@Test func resyncDoesNotAutoEnable() {
    var s = reduce(RuleState(), .power(PowerSnapshot(onAC: true, percent: 80)), RuleSettings())
    s = reduce(s, .resync(PowerSnapshot(onAC: false, percent: 80)), RuleSettings())
    #expect(s.reason == nil)
    #expect(s.lastPower == PowerSnapshot(onAC: false, percent: 80))
}

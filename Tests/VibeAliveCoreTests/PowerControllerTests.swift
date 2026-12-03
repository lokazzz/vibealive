import Foundation
import Testing
@testable import VibeAliveCore

final class FakeRunner: CommandRunner, @unchecked Sendable {
    var calls: [(String, [String])] = []
    var result = CommandResult(status: 0, stdout: "", stderr: "")
    func run(_ path: String, _ args: [String]) -> CommandResult {
        calls.append((path, args))
        return result
    }
}

@Test func setOnRunsExactCommand() throws {
    let r = FakeRunner()
    try PowerController(runner: r).setSleepDisabled(true)
    #expect(r.calls.count == 1)
    #expect(r.calls[0].0 == "/usr/bin/sudo")
    #expect(r.calls[0].1 == ["-n", "/usr/bin/pmset", "-a", "disablesleep", "1"])
}

@Test func setMapsPasswordError() {
    let r = FakeRunner()
    r.result = CommandResult(status: 1, stdout: "", stderr: "sudo: a password is required")
    #expect(throws: PowerError.helperMissing) { try PowerController(runner: r).setSleepDisabled(false) }
}

@Test func setMapsOtherError() {
    let r = FakeRunner()
    r.result = CommandResult(status: 1, stdout: "", stderr: "boom")
    #expect(throws: PowerError.commandFailed("boom")) { try PowerController(runner: r).setSleepDisabled(true) }
}

@Test func helperInstalledChecksSudoL() {
    let r = FakeRunner()
    let c = PowerController(runner: r)
    #expect(c.isHelperInstalled())
    #expect(r.calls[0].0 == "/usr/bin/sudo")
    #expect(r.calls[0].1 == ["-n", "-l", "/usr/bin/pmset", "-a", "disablesleep", "1"])
    r.result = CommandResult(status: 1, stdout: "", stderr: "")
    #expect(!c.isHelperInstalled())
}

@Test func readSleepDisabledParses() {
    let r = FakeRunner()
    r.result = CommandResult(status: 0, stdout: " SleepDisabled\t\t1\n", stderr: "")
    #expect(PowerController(runner: r).readSleepDisabled() == true)
    #expect(r.calls[0].0 == "/usr/bin/pmset")
    #expect(r.calls[0].1 == ["-g"])
}

@Test func sudoersExact() {
    #expect(sudoersContent(user: "alice") == "alice ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1\n")
}

@Test func installScriptRejectsBadUser() {
    #expect(installScript(user: "a b;rm") == "exit 1")
}

@Test func resetsOwnLeftover() {
    #expect(shouldResetOnLaunch(sleepDisabled: true, markerSet: true))
}

@Test func foreignSleepDisabledLeftAlone() {
    #expect(!shouldResetOnLaunch(sleepDisabled: true, markerSet: false))
    #expect(!shouldResetOnLaunch(sleepDisabled: false, markerSet: true))
    #expect(!shouldResetOnLaunch(sleepDisabled: nil, markerSet: true))
}

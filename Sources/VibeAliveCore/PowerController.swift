import Foundation

public enum PowerError: Error, Equatable {
    case helperMissing
    case commandFailed(String)
}

public struct PowerController: Sendable {
    static let sudo = "/usr/bin/sudo"
    static let pmset = "/usr/bin/pmset"

    private let runner: CommandRunner

    public init(runner: CommandRunner) {
        self.runner = runner
    }

    /// True when passwordless sudo for `pmset -a disablesleep` is configured.
    public func isHelperInstalled() -> Bool {
        runner.run(Self.sudo, ["-n", "-l", Self.pmset, "-a", "disablesleep", "1"]).status == 0
    }

    public func readSleepDisabled() -> Bool? {
        let r = runner.run(Self.pmset, ["-g"])
        guard r.status == 0 else { return nil }
        return parseSleepDisabled(r.stdout)
    }

    /// Turns the display off immediately (no root needed).
    public func sleepDisplayNow() {
        _ = runner.run(Self.pmset, ["displaysleepnow"])
    }

    public func setSleepDisabled(_ on: Bool) throws(PowerError) {
        let r = runner.run(Self.sudo, ["-n", Self.pmset, "-a", "disablesleep", on ? "1" : "0"])
        guard r.status == 0 else {
            if r.stderr.contains("password") { throw .helperMissing }
            throw .commandFailed(r.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

import Foundation

public let sudoersPath = "/etc/sudoers.d/vibealive"

public func sudoersContent(user: String) -> String {
    "\(user) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1\n"
}

/// Shell script (run as root) that writes, validates and installs the sudoers rule.
/// The temp file is created by root inside /etc/sudoers.d (root-only writable; sudo ignores
/// names containing a dot), so no user process can swap it between validation and install.
/// Returns "exit 1" for an unsafe user name.
public func installScript(user: String) -> String {
    guard user.range(of: "^[a-zA-Z0-9._-]+$", options: .regularExpression) != nil else { return "exit 1" }
    let content = sudoersContent(user: user)
    return [
        "set -e",
        "t=$(mktemp /etc/sudoers.d/.vibealive.XXXXXX)",
        "trap 'rm -f \"$t\"' EXIT",
        "printf '%s' '\(content)' > \"$t\"",
        "/usr/sbin/visudo -cf \"$t\"",
        "chown root:wheel \"$t\"",
        "chmod 0440 \"$t\"",
        "mv -f \"$t\" \(sudoersPath)",
    ].joined(separator: "\n")
}

public let uninstallScript = "/bin/rm -f \(sudoersPath)"

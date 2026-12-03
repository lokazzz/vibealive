import Foundation

/// Reads the `SleepDisabled` value from `pmset -g` output. Returns nil if the line is absent.
public func parseSleepDisabled(_ pmsetGOutput: String) -> Bool? {
    for line in pmsetGOutput.split(whereSeparator: \.isNewline) {
        let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
        guard parts.count >= 2, parts[0] == "SleepDisabled" else { continue }
        switch parts[1] {
        case "1": return true
        case "0": return false
        default: return nil
        }
    }
    return nil
}

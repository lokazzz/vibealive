import Foundation

public func statusText(reason: ActivationReason?, restoreFailed: Bool, foreignDisabled: Bool) -> String {
    switch reason {
    case .none:
        if restoreFailed { return "⚠️ Sleep still disabled – could not restore (retrying)" }
        return foreignDisabled ? "Sleep already disabled by another tool" : "Awake: OFF"
    case .manual: return "Awake: ON (manual)"
    case .autoUnplug: return "Awake: ON (auto – unplugged)"
    case let .timer(until): return "Awake: ON until \(until.formatted(date: .omitted, time: .shortened))"
    }
}

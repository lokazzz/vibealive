import Foundation

public enum ActivationReason: Equatable, Sendable {
    case manual
    case autoUnplug
    case timer(until: Date)
}

public struct PowerSnapshot: Equatable, Sendable {
    public var onAC: Bool
    public var percent: Int
    public init(onAC: Bool, percent: Int) {
        self.onAC = onAC
        self.percent = percent
    }
}

public struct RuleSettings: Equatable, Sendable {
    public var autoOnUnplug = true
    public var lowBatteryThreshold = 10
    public init() {}
}

public enum RuleEvent: Sendable {
    case userOn
    case userOff
    case userTimer(TimeInterval, now: Date)
    case power(PowerSnapshot)
    /// Record power state without applying transition rules (e.g. after a system wake).
    case resync(PowerSnapshot)
    case tick(now: Date)
}

public struct RuleState: Equatable, Sendable {
    /// nil = inactive
    public var reason: ActivationReason?
    public var lastPower: PowerSnapshot?
    /// User-visible note about the last change.
    public var message: String?
    public var isActive: Bool { reason != nil }
    public init(reason: ActivationReason? = nil, lastPower: PowerSnapshot? = nil, message: String? = nil) {
        self.reason = reason
        self.lastPower = lastPower
        self.message = message
    }
}

private func isLow(_ p: PowerSnapshot?, _ settings: RuleSettings) -> Bool {
    guard let p, !p.onAC else { return false }
    return p.percent <= settings.lowBatteryThreshold
}

public func reduce(_ s: RuleState, _ e: RuleEvent, _ settings: RuleSettings) -> RuleState {
    var next = s
    switch e {
    case .userOn, .userTimer:
        if isLow(s.lastPower, settings), let p = s.lastPower {
            next.reason = nil
            next.message = "Battery too low (\(p.percent)%)"
            return next
        }
        next.message = nil
        if case let .userTimer(duration, now) = e {
            next.reason = .timer(until: now.addingTimeInterval(duration))
        } else {
            next.reason = .manual
        }

    case .userOff:
        next.reason = nil
        next.message = nil

    case let .power(p):
        let wasOnAC = s.lastPower?.onAC == true
        if wasOnAC, !p.onAC, settings.autoOnUnplug, !s.isActive, p.percent > settings.lowBatteryThreshold {
            next.reason = .autoUnplug
            next.message = nil
        } else if p.onAC, s.reason == .autoUnplug {
            next.reason = nil
            next.message = nil
        } else if s.isActive, isLow(p, settings) {
            next.reason = nil
            next.message = "Turned off at \(p.percent)% battery"
        }
        next.lastPower = p

    case let .resync(p):
        next.lastPower = p

    case let .tick(now):
        if case let .timer(until) = s.reason, now >= until {
            next.reason = nil
            next.message = "Timer finished"
        }
    }
    return next
}

/// With sleep disabled, macOS keeps the built-in display lit when the lid closes.
/// Fires once each time "lid closed while the Mac is kept awake" becomes true.
public struct DisplayGuard: Sendable {
    private var wasClosedAndAwake = false
    public init() {}

    /// Returns true when the display should be forced off now.
    public mutating func update(lidClosed: Bool, keepingAwake: Bool) -> Bool {
        let now = lidClosed && keepingAwake
        defer { wasClosedAndAwake = now }
        return now && !wasClosedAndAwake
    }
}

/// Preferences domain shared by the app and the `vibealive` terminal command.
public let preferencesDomain = "com.local.vibealive"
/// Key: Bool, "turn the screen off when the lid closes". Default true.
public let lidDisplayOffKey = "lidDisplayOff"

/// Interprets the stored `lidDisplayOff` value; anything but an explicit `false` means on.
public func lidDisplayOffEnabled(_ stored: Any?) -> Bool {
    (stored as? Bool) ?? true
}

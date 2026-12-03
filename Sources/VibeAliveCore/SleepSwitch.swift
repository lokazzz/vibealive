/// Persists whether VibeAlive itself left `SleepDisabled = 1` (for crash recovery).
public protocol MarkerStore: AnyObject {
    var leftSleepDisabled: Bool { get set }
}

/// Turns `disablesleep` on/off but only ever restores what VibeAlive itself changed,
/// so a SleepDisabled=1 set by another tool is never reset.
public final class SleepSwitch {
    private let controller: PowerController
    private let marker: MarkerStore
    /// True while VibeAlive flipped SleepDisabled 0→1 and hasn't restored it yet.
    public private(set) var owns = false

    public init(controller: PowerController, marker: MarkerStore) {
        self.controller = controller
        self.marker = marker
    }

    public func activate() throws(PowerError) {
        guard !owns else { return }
        if controller.readSleepDisabled() == true { return } // already disabled by someone else
        marker.leftSleepDisabled = true // set before the call so a crash mid-call still recovers
        do {
            try controller.setSleepDisabled(true)
        } catch {
            marker.leftSleepDisabled = false
            throw error
        }
        owns = true
    }

    public func deactivate() throws(PowerError) {
        guard owns else { return }
        try controller.setSleepDisabled(false)
        owns = false
        marker.leftSleepDisabled = false
    }

    /// On launch: undo a SleepDisabled=1 we left behind. Keeps the marker until that actually succeeds.
    public func recoverOnLaunch() {
        guard marker.leftSleepDisabled else { return }
        let current = controller.readSleepDisabled()
        if current == false {
            marker.leftSleepDisabled = false
        } else if shouldResetOnLaunch(sleepDisabled: current, markerSet: true),
                  (try? controller.setSleepDisabled(false)) != nil {
            marker.leftSleepDisabled = false
        }
    }
}

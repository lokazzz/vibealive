/// Reset sleep on launch only if VibeAlive itself left it disabled (marker set) and it is still disabled.
public func shouldResetOnLaunch(sleepDisabled: Bool?, markerSet: Bool) -> Bool {
    sleepDisabled == true && markerSet
}

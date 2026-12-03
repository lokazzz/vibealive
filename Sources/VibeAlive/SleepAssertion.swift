import IOKit.pwr_mgt

/// Prevents idle *system* sleep while held. Never prevents display sleep.
final class SleepAssertion {
    private var id: IOPMAssertionID = 0
    private var held = false

    func hold() {
        guard !held else { return }
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertPreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "VibeAlive keeping Mac awake" as CFString,
            &id
        )
        held = result == kIOReturnSuccess
    }

    func release() {
        guard held else { return }
        IOPMAssertionRelease(id)
        held = false
    }
}

import Testing
@testable import VibeAliveCore

@Test func screenSettingDefaultsToOff() {
    #expect(lidDisplayOffEnabled(nil) == true)
    #expect(lidDisplayOffEnabled(false) == false)
    #expect(lidDisplayOffEnabled(true) == true)
    #expect(lidDisplayOffEnabled("garbage") == true)
}

@Test func reEnablingWithLidClosedTurnsScreenOff() {
    // Parsec session: screen kept on (setting false) while lid closed, then `vibealive screen off`.
    var g = DisplayGuard()
    var results: [Bool] = []
    results.append(g.update(lidClosed: true, keepingAwake: true && lidDisplayOffEnabled(false)))
    results.append(g.update(lidClosed: true, keepingAwake: true && lidDisplayOffEnabled(true)))
    #expect(results == [false, true])
}

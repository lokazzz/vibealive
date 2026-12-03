import Testing
@testable import VibeAliveCore

@Test func parsesEnabled()  { #expect(parseSleepDisabled("System-wide power settings:\n SleepDisabled\t\t1\nCurrently in use:\n sleep 1") == true) }
@Test func parsesDisabled() { #expect(parseSleepDisabled(" SleepDisabled\t\t0\n") == false) }
@Test func missingLine()    { #expect(parseSleepDisabled("Currently in use:\n sleep 1") == nil) }

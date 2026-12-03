import Testing
@testable import VibeAliveCore

@Test func lidCloseWhileAwakeForcesDisplayOff() {
    var g = DisplayGuard()
    var results: [Bool] = []
    results.append(g.update(lidClosed: false, keepingAwake: true))
    results.append(g.update(lidClosed: true, keepingAwake: true))
    #expect(results == [false, true])
}

@Test func onlyOncePerLidClose() {
    var g = DisplayGuard()
    var results: [Bool] = []
    results.append(g.update(lidClosed: true, keepingAwake: true))
    results.append(g.update(lidClosed: true, keepingAwake: true))
    results.append(g.update(lidClosed: false, keepingAwake: true))
    results.append(g.update(lidClosed: true, keepingAwake: true))
    #expect(results == [true, false, false, true])
}

@Test func turningOnWithLidAlreadyClosedForcesDisplayOff() {
    var g = DisplayGuard()
    var results: [Bool] = []
    results.append(g.update(lidClosed: true, keepingAwake: false))
    results.append(g.update(lidClosed: true, keepingAwake: true))
    #expect(results == [false, true])
}

@Test func notKeepingAwakeNeverForces() {
    var g = DisplayGuard()
    var results: [Bool] = []
    results.append(g.update(lidClosed: true, keepingAwake: false))
    results.append(g.update(lidClosed: false, keepingAwake: false))
    #expect(results == [false, false])
}

@Test func displaySleepCommand() {
    let r = FakeRunner()
    PowerController(runner: r).sleepDisplayNow()
    #expect(r.calls.count == 1)
    #expect(r.calls[0].0 == "/usr/bin/pmset")
    #expect(r.calls[0].1 == ["displaysleepnow"])
}

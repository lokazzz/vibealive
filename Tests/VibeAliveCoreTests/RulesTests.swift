import Foundation
import Testing
@testable import VibeAliveCore

private let ac = PowerSnapshot(onAC: true, percent: 80)
private func bat(_ n: Int) -> PowerSnapshot { PowerSnapshot(onAC: false, percent: n) }
private let defaults = RuleSettings()

private func run(_ events: [RuleEvent], settings: RuleSettings = defaults) -> RuleState {
    events.reduce(RuleState()) { reduce($0, $1, settings) }
}

@Test func unplugAutoEnables() {
    #expect(run([.power(ac), .power(bat(80))]).reason == .autoUnplug)
}

@Test func replugDisablesAuto() {
    #expect(run([.power(ac), .power(bat(80)), .power(ac)]).reason == nil)
}

@Test func replugKeepsManual() {
    #expect(run([.power(ac), .userOn, .power(bat(80)), .power(ac)]).reason == .manual)
}

@Test func lowBatteryCutsOff() {
    let s = run([.power(bat(50)), .userOn, .power(bat(10))])
    #expect(s.reason == nil)
    #expect(s.message?.contains("10%") == true)
}

@Test func noCutoffOnAC() {
    #expect(run([.power(ac), .userOn, .power(PowerSnapshot(onAC: true, percent: 5))]).reason == .manual)
}

@Test func percentChangeDoesNotReEnable() {
    #expect(run([.power(ac), .power(bat(80)), .userOff, .power(bat(79)), .power(bat(78))]).reason == nil)
}

@Test func manualOnBelowThresholdRefused() {
    let s = run([.power(bat(8)), .userOn])
    #expect(s.reason == nil)
    #expect(s.message?.contains("8%") == true)
}

@Test func autoOffWhenSettingDisabled() {
    var settings = RuleSettings()
    settings.autoOnUnplug = false
    #expect(run([.power(ac), .power(bat(80))], settings: settings).reason == nil)
}

@Test func unplugBelowThresholdNoAuto() {
    #expect(run([.power(ac), .power(bat(9))]).reason == nil)
}

@Test func timerExpires() {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    let started = run([.power(ac), .userTimer(1800, now: t0)])
    #expect(reduce(started, .tick(now: t0.addingTimeInterval(1799)), defaults).isActive)
    #expect(!reduce(started, .tick(now: t0.addingTimeInterval(1800)), defaults).isActive)
}

@Test func firstPowerEventNeverEnables() {
    #expect(run([.power(bat(80))]).reason == nil)
}

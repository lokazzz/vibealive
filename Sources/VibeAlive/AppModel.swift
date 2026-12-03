import AppKit
import Foundation
import Observation
import ServiceManagement
import VibeAliveCore

@MainActor
@Observable
final class AppModel {
    private enum Keys {
        static let autoOnUnplug = "autoOnUnplug"
        static let lowBatteryThreshold = "lowBatteryThreshold"
    }

    private(set) var state = RuleState()
    private(set) var power = PowerSnapshot(onAC: true, percent: 100)
    private(set) var helperInstalled = false
    private(set) var foreignSleepDisabled = false
    private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled

    var settings: RuleSettings {
        didSet {
            UserDefaults.standard.set(settings.autoOnUnplug, forKey: Keys.autoOnUnplug)
            UserDefaults.standard.set(settings.lowBatteryThreshold, forKey: Keys.lowBatteryThreshold)
            // Re-evaluate the low-battery rule against the new threshold.
            send(.power(power))
        }
    }

    @ObservationIgnored private let controller = PowerController(runner: ProcessRunner())
    @ObservationIgnored private lazy var sleepSwitch = SleepSwitch(controller: controller, marker: UserDefaultsMarker())
    /// True between NSWorkspace willSleep and didWake; power changes seen then never auto-enable.
    @ObservationIgnored private var systemAsleep = false
    @ObservationIgnored private let assertion = SleepAssertion()
    @ObservationIgnored private var monitor: BatteryMonitor?
    @ObservationIgnored private var tickTimer: Timer?
    @ObservationIgnored private var lidTimer: Timer?
    @ObservationIgnored private var displayGuard = DisplayGuard()
    @ObservationIgnored private var signalSources: [DispatchSourceSignal] = []
    /// Whether VibeAlive is currently keeping the Mac awake (switch + assertion).
    private(set) var applied = false

    /// We wanted to turn off but restoring sleep failed; sleep is still disabled.
    var restoreFailed: Bool { applied && !state.isActive }

    init() {
        var s = RuleSettings()
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Keys.autoOnUnplug) != nil {
            s.autoOnUnplug = defaults.bool(forKey: Keys.autoOnUnplug)
        }
        if defaults.object(forKey: Keys.lowBatteryThreshold) != nil {
            s.lowBatteryThreshold = defaults.integer(forKey: Keys.lowBatteryThreshold)
        }
        settings = s
        start()
    }

    // MARK: - Lifecycle

    private func start() {
        helperInstalled = controller.isHelperInstalled()

        // Crash recovery: undo a `disablesleep 1` that we ourselves left behind.
        sleepSwitch.recoverOnLaunch()

        let monitor = BatteryMonitor { [weak self] snapshot in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.send(self.systemAsleep ? .resync(snapshot) : .power(snapshot))
            }
        }
        self.monitor = monitor
        send(.power(monitor.current()))

        tickTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.send(.tick(now: Date())) }
        }

        // Lid watcher: with sleep disabled the built-in display stays lit when the lid closes, so turn it off.
        let lidTimer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkLid() }
        }
        RunLoop.main.add(lidTimer, forMode: .common)
        self.lidTimer = lidTimer

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.systemAsleep = true }
        }
        workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.systemAsleep = false
                // Changes that happened while asleep (e.g. unplugged in a bag) are recorded, not acted on.
                if let snapshot = self.monitor?.current() { self.send(.resync(snapshot)) }
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.shutdown() }
        }
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.shutdown() }
                exit(0)
            }
            src.resume()
            signalSources.append(src)
        }
        refreshForeign()
    }

    /// "Turn screen off when lid closes". Also changed from the terminal: `vibealive screen on|off`.
    var lidDisplayOff: Bool {
        get {
            access(keyPath: \.lidDisplayOff)
            return lidDisplayOffEnabled(UserDefaults.standard.object(forKey: lidDisplayOffKey))
        }
        set {
            withMutation(keyPath: \.lidDisplayOff) {
                UserDefaults.standard.set(newValue, forKey: lidDisplayOffKey)
            }
            checkLid()
        }
    }

    private func checkLid() {
        // Pick up changes written by the `vibealive` command (`defaults write`).
        CFPreferencesAppSynchronize(preferencesDomain as CFString)
        let keepingAwake = (applied || foreignSleepDisabled) && lidDisplayOffEnabled(
            UserDefaults.standard.object(forKey: lidDisplayOffKey))
        if displayGuard.update(lidClosed: Lid.isClosed(), keepingAwake: keepingAwake) {
            controller.sleepDisplayNow()
        }
    }

    /// Restore normal sleep. Safe to call more than once.
    func shutdown() {
        if applied { apply(false) }
    }

    // MARK: - Events

    func send(_ event: RuleEvent) {
        switch event {
        case let .power(p), let .resync(p): power = p
        default: break
        }
        var next = reduce(state, event, settings)
        if next.isActive != applied {
            if let error = apply(next.isActive) {
                next.reason = nil
                next.message = error
            }
        }
        state = next
        refreshForeign()
    }

    func toggle() { send(state.isActive ? .userOff : .userOn) }

    func startTimer(minutes: Int) { send(.userTimer(TimeInterval(minutes * 60), now: Date())) }

    /// Returns a user-facing error message on failure.
    @discardableResult
    private func apply(_ on: Bool) -> String? {
        do throws(PowerError) {
            if on { try sleepSwitch.activate() } else { try sleepSwitch.deactivate() }
        } catch {
            switch error {
            case .helperMissing:
                helperInstalled = false
                return on ? "Run “Set up (one-time)” first" : "Could not restore sleep: helper missing"
            case let .commandFailed(msg):
                return "pmset failed: \(msg)"
            }
        }
        applied = on
        if on { assertion.hold() } else { assertion.release() }
        return nil
    }

    private func refreshForeign() {
        foreignSleepDisabled = !sleepSwitch.owns && controller.readSleepDisabled() == true
    }

    // MARK: - Helper install

    func installHelper() {
        runAsAdmin(installScript(user: NSUserName()))
        helperInstalled = controller.isHelperInstalled()
        if helperInstalled { state.message = nil }
    }

    func uninstallHelper() {
        shutdown()
        state.reason = nil
        runAsAdmin(uninstallScript)
        helperInstalled = controller.isHelperInstalled()
    }

    private func runAsAdmin(_ script: String) {
        let escaped = script
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        var error: NSDictionary?
        NSAppleScript(source: "do shell script \"\(escaped)\" with administrator privileges")?
            .executeAndReturnError(&error)
        if let error, (error[NSAppleScript.errorNumber] as? Int) != -128 { // -128 = user cancelled
            state.message = "Setup failed: \(error[NSAppleScript.errorMessage] ?? "unknown error")"
        }
    }

    // MARK: - Login item

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            state.message = "Login item: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: - Display text

    var statusLine: String {
        statusText(reason: state.reason, restoreFailed: restoreFailed, foreignDisabled: foreignSleepDisabled)
    }

    var batteryLine: String {
        "Battery \(power.percent)% · \(power.onAC ? "charger connected" : "on battery")"
    }
}

/// Crash-recovery marker persisted in UserDefaults (flushed immediately).
final class UserDefaultsMarker: MarkerStore {
    private let key = "vibealive.leftSleepDisabled"
    var leftSleepDisabled: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set {
            UserDefaults.standard.set(newValue, forKey: key)
            UserDefaults.standard.synchronize()
        }
    }
}

import AppKit
import SwiftUI

@main
struct VibeAliveApp: App {
    @State private var model: AppModel

    init() {
        NSApplication.shared.setActivationPolicy(.accessory)
        _model = State(initialValue: AppModel())
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            Image(systemName: model.applied ? "cup.and.saucer.fill" : "cup.and.saucer")
        }
        .menuBarExtraStyle(.menu)
    }
}

private struct MenuContent: View {
    @Bindable var model: AppModel

    var body: some View {
        Text(model.statusLine)
        Text(model.batteryLine)
        if let message = model.state.message {
            Text(message)
        }
        Divider()

        Toggle("Keep awake now", isOn: Binding(
            get: { model.state.isActive },
            set: { _ in model.toggle() }
        ))
        Menu("Keep awake for") {
            Button("30 minutes") { model.startTimer(minutes: 30) }
            Button("1 hour") { model.startTimer(minutes: 60) }
            Button("2 hours") { model.startTimer(minutes: 120) }
        }
        Divider()

        Toggle("Turn on when charger unplugged", isOn: $model.settings.autoOnUnplug)
        Toggle("Turn screen off when lid closes", isOn: $model.lidDisplayOff)
        Picker("Turn off at battery", selection: $model.settings.lowBatteryThreshold) {
            ForEach([5, 10, 15, 20], id: \.self) { Text("\($0)%").tag($0) }
        }
        Toggle("Start at login", isOn: Binding(
            get: { model.launchAtLogin },
            set: { model.setLaunchAtLogin($0) }
        ))
        Divider()

        if !model.helperInstalled {
            Button("Set up (one-time)…") { model.installHelper() }
        } else {
            Button("Remove helper…") { model.uninstallHelper() }
        }
        Button("Quit VibeAlive") {
            model.shutdown()
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}

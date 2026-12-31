import SwiftUI
import ServiceManagement

struct GeneralSettingsTab: View {
    @Environment(AppState.self) private var appState
    @AppStorage(HistoryRetention.defaultsKey) private var retention: HistoryRetention = .current()
    @State private var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section {
                Picker("Keep History For", selection: $retention) {
                    ForEach(HistoryRetention.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .onChange(of: retention) { _, _ in
                    appState.clipboardMonitor.cleanUp(force: true)
                }
            } footer: {
                Text("Older clips are removed from history automatically. Pinboard clips are never removed automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Toggle("Launch at Login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, newValue in
                    // Reverting after a failure lands here again; without this check it would retry forever.
                    guard newValue != (SMAppService.mainApp.status == .enabled) else { return }
                    do {
                        if newValue {
                            try SMAppService.mainApp.register()
                        } else {
                            try SMAppService.mainApp.unregister()
                        }
                    } catch {
                        launchAtLogin = !newValue
                    }
                }
        }
        .formStyle(.grouped)
        .padding()
    }
}

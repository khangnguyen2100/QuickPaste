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
                    appState.clipboardMonitor.purgeExpiredHistory(force: true)
                }
            } footer: {
                Text("Older clips are removed from history automatically. Pinboard clips are never removed automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Toggle("Launch at Login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, newValue in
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

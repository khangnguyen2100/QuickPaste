import SwiftUI
import SwiftData

@main
struct QuickPasteApp: App {
    @StateObject private var updaterViewModel = CheckForUpdatesViewModel()
    private let appState = AppState()
    private let modelContainer = StoreManager.makeContainer()

    init() {
        appState.start(modelContainer: modelContainer)

        // NSApp doesn't exist yet while init runs.
        DispatchQueue.main.async { AppTheme.current().apply() }
        saveOnNotification(NSApplication.willTerminateNotification)
        saveOnNotification(NSApplication.didResignActiveNotification)
    }

    var body: some Scene {
        MenuBarExtra("QuickPaste", systemImage: "clipboard") {
            MenuBarContentView()
                .environment(appState)
                .environmentObject(updaterViewModel)
                .modelContainer(modelContainer)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(appState)
                .environmentObject(updaterViewModel)
                .modelContainer(modelContainer)
        }
    }

    private func saveOnNotification(_ name: Notification.Name) {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [modelContainer] _ in
            MainActor.assumeIsolated { try? modelContainer.mainContext.save() }
        }
    }
}

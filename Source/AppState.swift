import SwiftUI
import SwiftData
import KeyboardShortcuts

enum PanelTab: Equatable, Hashable {
    case history
    case pinboard(UUID)
}

struct PanelToast: Identifiable, Equatable {
    let id = UUID()
    let message: String
    let systemImage: String
}

/// Ties the services together and holds the UI state shared by the panel's views.
@MainActor
@Observable
final class AppState {
    let clipboardMonitor = ClipboardMonitor()
    let searchState = SearchState()
    @ObservationIgnored private let pasteService = PasteService()
    @ObservationIgnored private let panelController = PanelController()
    @ObservationIgnored private var modelContainer: ModelContainer?
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    var selectedTab: PanelTab = .history {
        didSet {
            guard selectedTab != oldValue else { return }
            searchState.clearSelection()
        }
    }
    private(set) var panelToast: PanelToast?
    /// The clip being dragged out of the grid, so a pinboard tab can accept it directly.
    @ObservationIgnored var draggedClipboardItemID: UUID?
    /// What the visible grid shows, in order. Keyboard navigation indexes into this.
    @ObservationIgnored var currentFilteredItems: [ClipboardItem] = []

    // Bumped to signal the views; the values themselves carry no meaning.
    private(set) var panelPresentationID = 0
    private(set) var deleteRequestID = 0
    private(set) var clearHistoryRequestID = 0

    func start(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        let context = modelContainer.mainContext
        ClipStore.detachSharedPinboardClips(in: context)
        clipboardMonitor.start(modelContext: context)
        panelController.onPanelWillHide = { [weak self] in self?.panelWillHide() }
        KeyboardShortcuts.onKeyDown(for: .toggleHistoryPanel) { [weak self] in self?.togglePanel() }
        pasteService.requestAccessibilityPermission()
    }

    // MARK: - Panel

    func togglePanel() {
        guard let modelContainer else { return }
        if !panelController.isVisible {
            clipboardMonitor.cleanUp()
        }
        panelController.toggle(modelContainer: modelContainer, appState: self)
    }

    func panelDidShow() {
        panelPresentationID += 1
        // Registered only while the panel is open: a global hotkey takes the keys away from every other app,
        // and the default ⇧⌘⌫ is Finder's Empty Trash.
        KeyboardShortcuts.removeHandler(for: .clearHistory)
        KeyboardShortcuts.onKeyDown(for: .clearHistory) { [weak self] in self?.clearHistoryRequestID += 1 }
    }

    private func panelWillHide() {
        KeyboardShortcuts.removeHandler(for: .clearHistory)
        toastTask?.cancel()
        panelToast = nil
        draggedClipboardItemID = nil
        searchState.reset()
        selectedTab = .history
    }

    func showToast(_ message: String, systemImage: String = "checkmark.circle.fill") {
        toastTask?.cancel()
        panelToast = PanelToast(message: message, systemImage: systemImage)
        toastTask = Task {
            try? await Task.sleep(for: .milliseconds(1400))
            guard !Task.isCancelled else { return }
            panelToast = nil
        }
    }

    func moveTab(by offset: Int) {
        guard let context = modelContainer?.mainContext else { return }
        let descriptor = FetchDescriptor<Pinboard>(sortBy: [SortDescriptor(\.displayOrder)])
        let pinboards = (try? context.fetch(descriptor)) ?? []
        let tabs = [.history] + pinboards.map { PanelTab.pinboard($0.id) }

        let currentIndex = tabs.firstIndex(of: selectedTab) ?? 0
        selectedTab = tabs[max(0, min(currentIndex + offset, tabs.count - 1))]
    }

    func requestDeleteSelected() {
        deleteRequestID += 1
    }

    // MARK: - Pasting

    /// Puts the items on the clipboard without pasting them.
    func copyToClipboard(_ item: ClipboardItem) {
        clipboardMonitor.skipNextChange()
        pasteService.write([item])
    }

    /// Pastes the items into the app the user came from and moves them to the top of History.
    func performPaste(_ items: [ClipboardItem]) {
        guard !items.isEmpty else { return }
        clipboardMonitor.skipNextChange()
        pasteService.write(items)
        if let context = modelContainer?.mainContext {
            ClipStore.recordPaste(items, in: context)
        }

        panelController.hidePanel { [panelController, pasteService] in
            panelController.returnFocusToPreviousApp()
            Task {
                // Give the previous app a moment to become the key app again.
                try? await Task.sleep(for: .milliseconds(50))
                pasteService.simulatePasteKeystroke()
            }
        }
    }

    // MARK: - Dragging

    func finishClipboardDrag() {
        draggedClipboardItemID = nil
        searchState.ensureSelection(itemCount: currentFilteredItems.count)
        panelController.restoreKeyboardNavigationFocus()

        // The system can move focus once more after the drop animation.
        Task {
            try? await Task.sleep(for: .milliseconds(80))
            panelController.restoreKeyboardNavigationFocus()
        }
    }
}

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

@MainActor
@Observable
final class AppState {
    let clipboardMonitor = ClipboardMonitor()
    let pasteService = PasteService()
    let panelController = PanelController()
    let searchState = SearchState()

    var selectedTab: PanelTab = .history {
        didSet {
            guard selectedTab != oldValue else { return }
            searchState.clearSelection()
        }
    }
    var previewItem: ClipboardItem?
    var panelToast: PanelToast?
    var panelPresentationID = 0
    var draggedClipboardItemID: UUID?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    private(set) var modelContainer: ModelContainer?

    /// Cached filtered items for keyboard navigation (updated by CardGridView)
    var currentFilteredItems: [ClipboardItem] = []

    func start(modelContext: ModelContext, modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        ClipStore.detachSharedPinboardClips(in: modelContext)
        clipboardMonitor.start(modelContext: modelContext)
        panelController.onPanelWillHide = { [weak self] in
            self?.searchState.reset()
            self?.previewItem = nil
        }
        setupHotkey()
        // Request accessibility permission up front for paste automation (shows a prompt on first run)
        pasteService.ensureAccessibilityPermission()
    }

    func togglePanel() {
        guard let container = modelContainer else { return }
        if !panelController.isVisible {
            clipboardMonitor.purgeExpiredHistory()
        }
        panelController.toggle(modelContainer: container, appState: self)
    }

    func markPanelPresented() {
        panelPresentationID += 1
    }

    func selectForPreview(_ item: ClipboardItem?) {
        previewItem = item
    }

    func showToast(_ message: String, systemImage: String = "checkmark.circle.fill") {
        toastTask?.cancel()
        panelToast = PanelToast(message: message, systemImage: systemImage)
        toastTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1400))
            guard !Task.isCancelled else { return }
            panelToast = nil
        }
    }

    func hidePanel() {
        previewItem = nil
        panelToast = nil
        toastTask?.cancel()
        draggedClipboardItemID = nil
        searchState.reset()
        selectedTab = .history
        panelController.hidePanel()
    }

    func performPaste(_ item: ClipboardItem) {
        bumpItemsToTopOfHistory([item])
        clipboardMonitor.skipNextChange()
        pasteService.paste(item: item)
        finishPaste()
    }

    func performPaste(_ items: [ClipboardItem]) {
        guard !items.isEmpty else { return }
        guard items.count > 1 else {
            performPaste(items[0])
            return
        }
        bumpItemsToTopOfHistory(items)
        clipboardMonitor.skipNextChange()
        pasteService.pasteItems(items)
        finishPaste()
    }

    /// Pushes pasted items to the top of History; pinboard clips are added to History as their own copy.
    private func bumpItemsToTopOfHistory(_ items: [ClipboardItem]) {
        guard let context = modelContainer?.mainContext else { return }
        ClipStore.recordPaste(items, in: context)
    }

    private func finishPaste() {
        previewItem = nil
        panelToast = nil
        toastTask?.cancel()
        draggedClipboardItemID = nil
        searchState.reset()
        selectedTab = .history
        panelController.hidePanel { [pasteService] in
            // Paste after the panel fully closes and focus returns to the previous app
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(50))
                pasteService.simulatePasteKeystroke()
            }
        }
    }

    func moveTab(by offset: Int) {
        guard let container = modelContainer else { return }
        let context = container.mainContext
        let descriptor = FetchDescriptor<Pinboard>(sortBy: [SortDescriptor(\.displayOrder)])
        let pinboards = (try? context.fetch(descriptor)) ?? []

        var tabs: [PanelTab] = [.history]
        tabs.append(contentsOf: pinboards.map { PanelTab.pinboard($0.id) })

        guard let currentIndex = tabs.firstIndex(of: selectedTab) else {
            selectedTab = .history
            return
        }
        let nextIndex = max(0, min(currentIndex + offset, tabs.count - 1))
        guard nextIndex != currentIndex else { return }
        selectedTab = tabs[nextIndex]
    }

    var deleteRequestID = 0

    func requestDeleteSelected() {
        deleteRequestID += 1
    }

    func finishClipboardDrag() {
        draggedClipboardItemID = nil
        searchState.ensureSelection(itemCount: currentFilteredItems.count)
        panelController.restoreKeyboardNavigationFocus(activateApp: true)

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            panelController.restoreKeyboardNavigationFocus(activateApp: true)
        }
    }

    var clearHistoryRequested = false

    private func setupHotkey() {
        KeyboardShortcuts.onKeyDown(for: .toggleHistoryPanel) { [weak self] in
            Task { @MainActor in
                self?.togglePanel()
            }
        }
        KeyboardShortcuts.onKeyDown(for: .clearHistory) { [weak self] in
            Task { @MainActor in
                guard self?.panelController.isVisible == true else { return }
                self?.clearHistoryRequested = true
            }
        }
    }
}

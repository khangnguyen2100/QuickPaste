import AppKit
import SwiftUI
import SwiftData

@MainActor
@Observable
final class PanelController {
    private var panel: QuickPastePanel?
    private var quickLookPanel: ClipboardQuickLookPanel?
    private var quickLookItem: ClipboardItem?
    private(set) var isVisible: Bool = false
    private var clickMonitor: Any?
    private var mouseMonitor: Any?
    private var keyMonitor: Any?
    var onPanelWillHide: (() -> Void)?
    weak var appState: AppState?

    private let baseHeight: CGFloat = 280
    private let minimumPanelWidth: CGFloat = 720
    private let maximumScreenWidthRatio: CGFloat = 0.95

    func toggle(modelContainer: ModelContainer, appState: AppState) {
        if isVisible {
            hidePanel()
        } else {
            showPanel(modelContainer: modelContainer, appState: appState)
        }
    }

    func showPanel(modelContainer: ModelContainer, appState: AppState) {
        guard !isVisible else { return }
        self.appState = appState
        appState.selectedTab = .history

        let screen = NSScreen.main ?? NSScreen.screens.first!
        let screenFrame = screen.visibleFrame
        let itemCount = visibleItemCount(modelContainer: modelContainer, selectedTab: appState.selectedTab)
        let endFrame = panelFrame(in: screenFrame, itemCount: itemCount, y: screenFrame.origin.y)
        let startFrame = endFrame.offsetBy(dx: 0, dy: -endFrame.height)

        if panel == nil {
            panel = QuickPastePanel(contentRect: startFrame)

            let hostingView = NSHostingView(
                rootView: HistoryPanelView()
                    .environment(appState)
                    .modelContainer(modelContainer)
            )
            panel?.contentView = hostingView
        } else {
            panel?.setFrame(startFrame, display: false)
        }

        panel?.orderFrontRegardless()
        panel?.makeKey()
        panel?.makeFirstResponder(nil)
        panel?.contentView?.layoutSubtreeIfNeeded()
        panel?.displayIfNeeded()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel?.animator().setFrame(endFrame, display: true)
        }

        isVisible = true
        appState.markPanelPresented()
        installClickMonitor()
        installMouseMonitor()
        installKeyMonitor()
    }

    func resizeToContentItemCount(_ itemCount: Int, animated: Bool = true) {
        guard isVisible, let panel else { return }

        let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first!
        let screenFrame = screen.visibleFrame
        let targetFrame = panelFrame(in: screenFrame, itemCount: itemCount, y: panel.frame.origin.y)

        guard abs(panel.frame.width - targetFrame.width) > 1 ||
              abs(panel.frame.origin.x - targetFrame.origin.x) > 1 else {
            return
        }

        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(targetFrame, display: true)
            }
        } else {
            panel.setFrame(targetFrame, display: true)
        }
    }

    func restoreKeyboardNavigationFocus(activateApp: Bool = false) {
        guard isVisible, let panel else { return }
        if activateApp {
            NSApp.activate(ignoringOtherApps: true)
        }
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(nil)
    }

    func hidePanel(completion: (@MainActor () -> Void)? = nil) {
        guard isVisible, let panel else {
            completion?()
            return
        }
        panel.makeFirstResponder(nil)
        onPanelWillHide?()
        hideQuickLook()

        let screenFrame = (NSScreen.main ?? NSScreen.screens.first!).visibleFrame
        let panelHeight = panel.frame.height

        let offscreenFrame = NSRect(
            x: panel.frame.origin.x,
            y: screenFrame.origin.y - panelHeight,
            width: panel.frame.width,
            height: panelHeight
        )

        removeClickMonitor()
        removeMouseMonitor()
        removeKeyMonitor()

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.15
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(offscreenFrame, display: true)
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                panel.orderOut(nil)
                self?.isVisible = false
                completion?()
            }
        })
    }

    // MARK: - Click Monitor (dismiss on outside click)

    private func installClickMonitor() {
        clickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .leftMouseUp]
        ) { [weak self] event in
            Task { @MainActor in
                guard let self, self.isVisible else { return }
                if event.type == .leftMouseUp, self.appState?.draggedClipboardItemID != nil {
                    self.appState?.finishClipboardDrag()
                    return
                }
                if let panel = self.panel,
                   !panel.frame.contains(NSEvent.mouseLocation) {
                    self.hidePanel()
                }
            }
        }
    }

    private func removeClickMonitor() {
        if let monitor = clickMonitor {
            NSEvent.removeMonitor(monitor)
            clickMonitor = nil
        }
    }

    // MARK: - Mouse Monitor (release search focus before card clicks)

    private func installMouseMonitor() {
        mouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .leftMouseUp]
        ) { [weak self] event in
            MainActor.assumeIsolated { [weak self] in
                guard let self else { return }
                if event.type == .leftMouseUp, self.appState?.draggedClipboardItemID != nil {
                    self.appState?.finishClipboardDrag()
                } else {
                    self.releaseTextFocusIfNeeded(for: event)
                }
            }
            return event
        }
    }

    private func removeMouseMonitor() {
        if let monitor = mouseMonitor {
            NSEvent.removeMonitor(monitor)
            mouseMonitor = nil
        }
    }

    private func releaseTextFocusIfNeeded(for event: NSEvent) {
        guard isVisible, let panel else { return }

        let screenPoint = NSEvent.mouseLocation
        guard panel.frame.contains(screenPoint) else { return }

        if isTextInputFocused(in: panel),
           !eventHitsTextInput(event, in: panel) {
            panel.makeFirstResponder(nil)
        }
    }

    private func isTextInputFocused(in panel: NSPanel) -> Bool {
        guard let firstResponder = panel.firstResponder else { return false }
        return firstResponder is NSTextView || firstResponder is NSTextField
    }

    private func eventHitsTextInput(_ event: NSEvent, in panel: NSPanel) -> Bool {
        guard let contentView = panel.contentView else { return false }
        let locationInContent = contentView.convert(event.locationInWindow, from: nil)
        guard let hitView = contentView.hitTest(locationInContent) else { return false }

        var view: NSView? = hitView
        while let current = view {
            if current is NSTextField || current is NSTextView {
                return true
            }
            view = current.superview
        }
        return false
    }

    // MARK: - Key Monitor (arrow keys, space, esc, return)

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let handled: Bool = MainActor.assumeIsolated { [weak self] in
                guard let self else { return false }
                return self.handleKeyDown(event)
            }
            return handled ? nil : event
        }
    }

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        guard isVisible else { return false }

        let ownsKeyWindow = (panel?.isKeyWindow == true) || (quickLookPanel?.isKeyWindow == true)
        guard ownsKeyWindow else { return false }

        let keyCode = event.keyCode
        let modifiers = event.modifierFlags

        if quickLookPanel != nil {
            return processKey(keyCode, modifiers: modifiers)
        }

        let textFieldFocused: Bool = {
            guard let firstResponder = panel?.firstResponder else { return false }
            return firstResponder is NSTextView || firstResponder is NSTextField
        }()

        if textFieldFocused {
            switch keyCode {
            case 53, 123, 124, 36:
                return processKey(keyCode, modifiers: modifiers)
            default:
                return false
            }
        }

        // When the search field isn't focused, typing a normal character auto-focuses it and inserts the input.
        if isTypingKey(event), let characters = event.characters, !characters.isEmpty {
            appState?.searchState.beginSearch(with: characters)
            return true
        }

        return processKey(keyCode, modifiers: modifiers)
    }

    /// Determines whether the input is a normal character that should start a search (excludes Space/modifier combos/control characters).
    private func isTypingKey(_ event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .control, .option]).isEmpty == false {
            return false
        }
        guard let scalars = event.charactersIgnoringModifiers?.unicodeScalars,
              scalars.count == 1,
              let scalar = scalars.first else {
            return false
        }
        let allowed = CharacterSet.alphanumerics
            .union(.punctuationCharacters)
            .union(.symbols)
        return allowed.contains(scalar)
    }

    private func processKey(_ keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard let appState, isVisible else { return false }
        let items = appState.currentFilteredItems
        let maxIndex = items.count - 1

        // Cmd+←/→ : move between Pinboard tabs
        if modifiers.contains(.command), keyCode == 123 || keyCode == 124 {
            appState.moveTab(by: keyCode == 124 ? 1 : -1)
            return true
        }

        let extendSelection = modifiers.contains(.shift)

        switch keyCode {
        case 51, 117: // Delete / Forward Delete - delete selected items
            if quickLookPanel != nil { return false }
            appState.requestDeleteSelected()
            return true

        case 53: // Escape
            if quickLookPanel != nil {
                hideQuickLook()
                return true
            }
            if appState.previewItem != nil {
                appState.searchState.selectedIndex = nil
                appState.selectForPreview(nil)
                return true
            }
            if appState.searchState.isActive {
                appState.searchState.reset()
                return true
            }
            if appState.selectedTab != .history {
                appState.selectedTab = .history
                return true
            }
            appState.hidePanel()
            return true

        case 123: // Left arrow
            appState.searchState.moveSelection(by: -1, maxIndex: maxIndex, extend: extendSelection)
            if let idx = appState.searchState.selectedIndex, idx < items.count {
                if quickLookPanel != nil {
                    updateQuickLook(for: items[idx])
                } else if appState.previewItem != nil {
                    appState.previewItem = items[idx]
                }
            }
            return true

        case 124: // Right arrow
            appState.searchState.moveSelection(by: 1, maxIndex: maxIndex, extend: extendSelection)
            if let idx = appState.searchState.selectedIndex, idx < items.count {
                if quickLookPanel != nil {
                    updateQuickLook(for: items[idx])
                } else if appState.previewItem != nil {
                    appState.previewItem = items[idx]
                }
            }
            return true

        case 49: // Space - toggle preview
            if quickLookPanel != nil {
                hideQuickLook()
                return true
            }
            if appState.previewItem != nil {
                withAnimation(.easeOut(duration: 0.2)) {
                    appState.selectForPreview(nil)
                }
                return true
            }
            if let idx = appState.searchState.selectedIndex, idx < items.count {
                let item = items[idx]
                showQuickLook(item: item)
                return true
            }
            return false

        case 36: // Return - paste
            if let item = quickLookItem {
                appState.performPaste(item)
                return true
            }

            let selectedItems = MultiPastePlanner.orderedIndices(appState.searchState.selectedIndices)
                .compactMap { $0 < items.count ? items[$0] : nil }
            if selectedItems.count > 1 {
                appState.performPaste(selectedItems)
                return true
            }
            guard let idx = appState.searchState.selectedIndex,
                  idx < items.count else { return false }
            appState.performPaste(items[idx])
            return true

        default:
            return false
        }
    }

    // MARK: - Clipboard Quick Look

    private func showQuickLook(item: ClipboardItem) {
        guard let appState else { return }

        appState.selectForPreview(nil)
        quickLookItem = item

        let screen = NSScreen.main ?? NSScreen.screens.first!
        let screenFrame = screen.visibleFrame

        let panel: ClipboardQuickLookPanel
        if let existing = quickLookPanel {
            panel = existing
            panel.setFrame(screenFrame, display: false)
        } else {
            panel = ClipboardQuickLookPanel(contentRect: screenFrame)
            quickLookPanel = panel
        }

        panel.contentView = NSHostingView(
            rootView: ClipboardQuickLookView(
                item: item,
                shelfHeight: baseHeight,
                onClose: { [weak self] in
                    self?.hideQuickLook()
                },
                onPaste: { [weak appState] in
                    appState?.performPaste(item)
                }
            )
            .environment(appState)
        )

        panel.orderFrontRegardless()
        panel.makeKey()
    }

    private func updateQuickLook(for item: ClipboardItem) {
        guard quickLookPanel != nil else { return }
        showQuickLook(item: item)
    }

    private func hideQuickLook() {
        quickLookPanel?.orderOut(nil)
        quickLookPanel = nil
        quickLookItem = nil
        panel?.makeKey()
    }

    private func removeKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    private func visibleItemCount(modelContainer: ModelContainer, selectedTab: PanelTab) -> Int {
        let context = modelContainer.mainContext

        switch selectedTab {
        case .history:
            let descriptor = FetchDescriptor<ClipboardItem>()
            return (try? context.fetchCount(descriptor)) ?? 0

        case .pinboard(let pinboardId):
            var descriptor = FetchDescriptor<Pinboard>(
                predicate: #Predicate { pinboard in
                    pinboard.id == pinboardId
                }
            )
            descriptor.fetchLimit = 1
            guard let pinboard = try? context.fetch(descriptor).first else { return 0 }
            return pinboard.entries.filter { !$0.isDeleted && $0.clipboardItem != nil }.count
        }
    }

    private func panelFrame(in screenFrame: NSRect, itemCount: Int, y: CGFloat) -> NSRect {
        let panelWidth = targetPanelWidth(for: itemCount, screenWidth: screenFrame.width)
        let panelX = screenFrame.midX - panelWidth / 2

        return NSRect(
            x: panelX,
            y: y,
            width: panelWidth,
            height: baseHeight
        )
    }

    private func targetPanelWidth(for itemCount: Int, screenWidth: CGFloat) -> CGFloat {
        // Panel width is a consistent ratio of the screen across all screen sizes.
        let screenMaxWidth = max(360, screenWidth - 48)
        let ratioWidth = screenWidth * maximumScreenWidthRatio
        return min(screenMaxWidth, max(minimumPanelWidth, ratioWidth))
    }
}

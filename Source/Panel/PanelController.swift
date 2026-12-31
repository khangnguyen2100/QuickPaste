import AppKit
import SwiftUI
import SwiftData

/// Shows and hides the history panel and its Quick Look overlay, and routes their mouse and keyboard events.
@MainActor
final class PanelController {
    /// Called once whenever the panel starts hiding, whatever caused it.
    var onPanelWillHide: (() -> Void)?

    private weak var appState: AppState?
    private var panel: QuickPastePanel?
    private var contentView: NSView?
    private var presentation = PanelPresentation()
    private var hideCompletions: [@MainActor () -> Void] = []
    private let monitors = PanelEventMonitors()
    private var previousApp: NSRunningApplication?

    private var quickLookPanel: QuickPastePanel?
    private var quickLookItem: ClipboardItem?

    var isVisible: Bool { presentation.isVisible }

    /// The screen to open on. By default the one with keyboard focus, which is where a paste would land.
    private let targetScreen: @MainActor () -> NSScreen?

    init(targetScreen: @escaping @MainActor () -> NSScreen? = { NSScreen.main ?? NSScreen.screens.first }) {
        self.targetScreen = targetScreen
        observeDisplayChanges()
    }

    // MARK: - Showing

    func toggle(modelContainer: ModelContainer, appState: AppState) {
        let action = PanelPresentation.toggleAction(
            isVisible: isVisible,
            isOnActiveSpace: panel?.isOnActiveSpace == true,
            isOnTargetScreen: panel?.screen == targetScreen()
        )
        switch action {
        case .show: showPanel(modelContainer: modelContainer, appState: appState)
        case .hide: hidePanel()
        }
    }

    /// Opens the panel on the active screen and Space, moving it there if it is already open somewhere else.
    func showPanel(modelContainer: ModelContainer, appState: AppState) {
        guard let screen = targetScreen() else { return }
        let wasVisible = isVisible
        self.appState = appState

        let frame = PanelGeometry.panelFrame(in: screen.visibleFrame)
        let panel = self.panel ?? makePanel(frame: frame, modelContainer: modelContainer, appState: appState)
        if wasVisible {
            closeQuickLook()
            panel.orderOut(nil)
        } else {
            rememberPreviousApp()
        }

        presentation.show()
        hideCompletions = []

        panel.setFrame(frame, display: false)
        contentView?.frame = PanelGeometry.hiddenContentFrame(in: NSRect(origin: .zero, size: frame.size))
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(nil)
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        slideContent(toVisible: true) { [weak panel] in panel?.invalidateShadow() }

        appState.panelDidShow()
        monitors.start(
            onMouseOutsideApp: { [weak self] in self?.handleMouseOutsideApp($0) },
            onMouseInApp: { [weak self] in self?.handleMouseInApp($0) },
            onKeyDown: { [weak self] in self?.handleKeyDown($0) ?? false }
        )
    }

    private func makePanel(frame: NSRect, modelContainer: ModelContainer, appState: AppState) -> QuickPastePanel {
        let panel = QuickPastePanel(contentRect: frame, hasShadow: true)
        let content = NSHostingView(
            rootView: HistoryPanelView()
                .environment(appState)
                .modelContainer(modelContainer)
        )
        // The content slides inside a fixed container; see PanelGeometry.hiddenContentFrame.
        let container = NSView(frame: NSRect(origin: .zero, size: frame.size))
        container.clipsToBounds = true
        content.sizingOptions = []
        content.frame = container.bounds
        content.autoresizingMask = [.width, .height]
        container.addSubview(content)
        panel.contentView = container

        self.panel = panel
        contentView = content
        return panel
    }

    // MARK: - Hiding

    /// `completion` runs once the panel is off screen, or right away if it already is.
    func hidePanel(animated: Bool = true, completion: (@MainActor () -> Void)? = nil) {
        guard let panel, presentation.phase != .hidden else {
            completion?()
            return
        }
        if let completion { hideCompletions.append(completion) }
        guard let token = presentation.beginHide() else { return }

        monitors.stop()
        panel.makeFirstResponder(nil)
        closeQuickLook()
        onPanelWillHide?()

        if animated {
            slideContent(toVisible: false) { [weak self] in self?.finishHide(token) }
        } else {
            finishHide(token)
        }
    }

    private func finishHide(_ token: Int) {
        guard presentation.finishHide(token) else { return }
        panel?.orderOut(nil)
        let completions = hideCompletions
        hideCompletions = []
        completions.forEach { $0() }
    }

    private func slideContent(toVisible visible: Bool, completion: @escaping @MainActor () -> Void) {
        guard let contentView, let bounds = panel?.contentView?.bounds else {
            completion()
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.15
            context.timingFunction = CAMediaTimingFunction(name: visible ? .easeOut : .easeIn)
            contentView.animator().frame = visible ? bounds : PanelGeometry.hiddenContentFrame(in: bounds)
        }, completionHandler: {
            Task { @MainActor in completion() }
        })
    }

    private func observeDisplayChanges() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.hidePanel(animated: false) }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.panel?.isOnActiveSpace == false else { return }
                self.hidePanel(animated: false)
            }
        }
    }

    // MARK: - Focus

    func restoreKeyboardNavigationFocus() {
        guard isVisible, let panel else { return }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(nil)
    }

    private func rememberPreviousApp() {
        let frontmost = NSWorkspace.shared.frontmostApplication
        previousApp = frontmost == .current ? nil : frontmost
    }

    /// Hands focus back if something (such as a drag onto a pinboard) activated QuickPaste while the panel was open.
    func returnFocusToPreviousApp() {
        guard NSApp.isActive, let previousApp, !previousApp.isTerminated else { return }
        NSApp.yieldActivation(to: previousApp)
        previousApp.activate()
    }

    // MARK: - Mouse

    private func handleMouseOutsideApp(_ type: NSEvent.EventType) {
        guard isVisible, let panel else { return }
        if finishDragIfNeeded(type) { return }
        if !panel.frame.contains(NSEvent.mouseLocation) {
            hidePanel()
        }
    }

    private func handleMouseInApp(_ event: NSEvent) {
        if finishDragIfNeeded(event.type) { return }
        releaseTextFocusIfNeeded(for: event)
    }

    private func finishDragIfNeeded(_ type: NSEvent.EventType) -> Bool {
        guard type == .leftMouseUp, let appState, appState.draggedClipboardItemID != nil else { return false }
        appState.finishClipboardDrag()
        return true
    }

    /// Clicking a card ends search editing, so the arrow keys move the selection again.
    private func releaseTextFocusIfNeeded(for event: NSEvent) {
        guard isVisible, let panel, event.window === panel,
              isEditingText, !eventHitsTextInput(event, in: panel) else { return }
        panel.makeFirstResponder(nil)
    }

    private var isEditingText: Bool {
        Self.isTextInput(panel?.firstResponder)
    }

    private static func isTextInput(_ responder: NSResponder?) -> Bool {
        responder is NSTextView || responder is NSTextField
    }

    private func eventHitsTextInput(_ event: NSEvent, in panel: NSPanel) -> Bool {
        // The container is the window's root content view, so window and container coordinates match.
        var view = panel.contentView?.hitTest(event.locationInWindow)
        while let current = view {
            if Self.isTextInput(current) { return true }
            view = current.superview
        }
        return false
    }

    // MARK: - Keyboard

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        guard isVisible, panel?.isKeyWindow == true || quickLookPanel?.isKeyWindow == true else { return false }

        let command = PanelKeyCommand(keyCode: event.keyCode, modifiers: event.modifierFlags)

        if quickLookPanel == nil {
            if isEditingText {
                guard let command, command.worksWhileEditingText else { return false }
                return perform(command)
            }
            if PanelKeyCommand.startsSearch(
                charactersIgnoringModifiers: event.charactersIgnoringModifiers,
                modifiers: event.modifierFlags
            ), let characters = event.characters, !characters.isEmpty {
                appState?.searchState.beginSearch(with: characters)
                return true
            }
        }

        guard let command else { return false }
        return perform(command)
    }

    /// Returns false when the command doesn't apply right now, so the key goes through to the views.
    private func perform(_ command: PanelKeyCommand) -> Bool {
        guard let appState else { return false }
        let items = appState.currentFilteredItems

        switch command {
        case .switchTab(let offset):
            closeQuickLook()
            appState.moveTab(by: offset)
            return true

        case .moveSelection(let offset, let extend):
            appState.searchState.moveSelection(by: offset, maxIndex: items.count - 1, extend: extend)
            if quickLookPanel != nil, let item = selectedItem(in: items) {
                showQuickLook(item)
            }
            return true

        case .deleteSelection:
            guard quickLookPanel == nil else { return false }
            appState.requestDeleteSelected()
            return true

        case .toggleQuickLook:
            if quickLookPanel != nil {
                closeQuickLook()
                return true
            }
            guard let item = selectedItem(in: items) else { return false }
            showQuickLook(item)
            return true

        case .paste:
            if let quickLookItem {
                appState.performPaste([quickLookItem])
                return true
            }
            let selected = MultiPastePlanner.orderedIndices(appState.searchState.selectedIndices)
                .filter(items.indices.contains)
                .map { items[$0] }
            guard !selected.isEmpty else { return false }
            appState.performPaste(selected)
            return true

        case .dismiss:
            dismissTopmostLayer(appState)
            return true
        }
    }

    /// Escape backs out one step at a time: Quick Look, then search, then the pinboard, then the panel.
    private func dismissTopmostLayer(_ appState: AppState) {
        if quickLookPanel != nil {
            closeQuickLook()
        } else if appState.searchState.isActive {
            appState.searchState.reset()
        } else if appState.selectedTab != .history {
            appState.selectedTab = .history
        } else {
            hidePanel()
        }
    }

    private func selectedItem(in items: [ClipboardItem]) -> ClipboardItem? {
        guard let index = appState?.searchState.selectedIndex, items.indices.contains(index) else { return nil }
        return items[index]
    }

    // MARK: - Quick Look

    private func showQuickLook(_ item: ClipboardItem) {
        guard let appState, let screen = panel?.screen ?? targetScreen() else { return }

        let quickLook = quickLookPanel ?? QuickPastePanel(contentRect: screen.visibleFrame, hasShadow: false)
        quickLook.setFrame(screen.visibleFrame, display: false)
        quickLook.contentView = NSHostingView(
            rootView: ClipboardQuickLookView(
                item: item,
                shelfHeight: PanelGeometry.height,
                onClose: { [weak self] in self?.closeQuickLook() },
                onPaste: { [weak appState] in appState?.performPaste([item]) }
            )
        )
        quickLookPanel = quickLook
        quickLookItem = item
        quickLook.orderFrontRegardless()
        quickLook.makeKey()
    }

    private func closeQuickLook() {
        guard let quickLookPanel else { return }
        quickLookPanel.orderOut(nil)
        self.quickLookPanel = nil
        quickLookItem = nil
        if isVisible { panel?.makeKey() }
    }
}

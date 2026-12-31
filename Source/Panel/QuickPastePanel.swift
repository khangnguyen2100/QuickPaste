import AppKit

/// Borderless floating panel that takes keyboard input without activating the app.
@MainActor
final class QuickPastePanel: NSPanel {

    init(contentRect: NSRect, hasShadow: Bool) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )

        level = .floating
        // Not .canJoinAllSpaces: that joins the Spaces of one display only, and a panel that loses a Space never
        // gets it back by being reopened. .moveToActiveSpace is re-evaluated every time the panel is ordered front.
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        self.hasShadow = hasShadow
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

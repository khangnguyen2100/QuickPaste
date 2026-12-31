import Foundation

/// Pure layout math for the history panel.
enum PanelGeometry {
    static let height: CGFloat = 280
    private static let minimumWidth: CGFloat = 720
    private static let screenWidthRatio: CGFloat = 0.95
    private static let screenMargin: CGFloat = 48

    /// The panel's frame, centered on the bottom edge of `screenFrame`.
    static func panelFrame(in screenFrame: NSRect) -> NSRect {
        let available = max(360, screenFrame.width - screenMargin)
        let width = min(available, max(minimumWidth, screenFrame.width * screenWidthRatio))
        return NSRect(x: screenFrame.midX - width / 2, y: screenFrame.minY, width: width, height: height)
    }

    /// Where the content waits before sliding in: directly below the window's bounds, clipped by the window.
    ///
    /// The window itself must never move off its screen. Another display may be stacked there, and macOS
    /// would hand the panel over to that display and its Spaces halfway through the animation.
    static func hiddenContentFrame(in bounds: NSRect) -> NSRect {
        bounds.offsetBy(dx: 0, dy: -bounds.height)
    }
}

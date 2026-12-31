import XCTest

/// Screen coordinates mirror a real setup: laptop at the origin, 1080p external display stacked above it.
final class PanelGeometryTests: XCTestCase {

    private let laptop = NSRect(x: 0, y: 0, width: 1512, height: 949)
    private let externalAbove = NSRect(x: -229, y: 982, width: 1920, height: 1080)
    private let externalLeft = NSRect(x: -1920, y: 0, width: 1920, height: 1080)

    func testPanelSitsAtBottomOfItsOwnScreen() {
        for screen in [laptop, externalAbove, externalLeft] {
            let frame = PanelGeometry.panelFrame(in: screen)
            XCTAssertEqual(frame.minY, screen.minY)
            XCTAssertEqual(frame.midX, screen.midX, accuracy: 0.5)
            XCTAssertEqual(frame.height, PanelGeometry.height)
        }
    }

    /// Regression: the panel used to slide in from below the target screen, which is the laptop when displays are stacked.
    func testPanelNeverOverlapsAnotherStackedScreen() {
        let frame = PanelGeometry.panelFrame(in: externalAbove)
        XCTAssertTrue(externalAbove.contains(frame))
        XCTAssertFalse(frame.intersects(laptop))
    }

    /// The slide happens inside the window, so the hidden content must be fully below the window's own bounds.
    func testHiddenContentIsFullyClippedByWindow() {
        let bounds = NSRect(x: 0, y: 0, width: 1000, height: PanelGeometry.height)
        let hidden = PanelGeometry.hiddenContentFrame(in: bounds)
        XCTAssertEqual(hidden.size, bounds.size)
        XCTAssertLessThanOrEqual(hidden.maxY, bounds.minY)
    }

    func testPanelFitsNarrowScreens() {
        let narrow = NSRect(x: 0, y: 0, width: 700, height: 500)
        XCTAssertLessThanOrEqual(PanelGeometry.panelFrame(in: narrow).width, narrow.width)
    }

    func testPanelUsesWidthRatioOnWideScreens() {
        XCTAssertEqual(PanelGeometry.panelFrame(in: externalAbove).width, 1920 * 0.95, accuracy: 0.5)
    }
}

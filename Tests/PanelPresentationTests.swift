import XCTest

final class PanelPresentationTests: XCTestCase {

    // MARK: - Toggle

    func testToggleShowsWhenHidden() {
        XCTAssertEqual(PanelPresentation.toggleAction(isVisible: false, isOnActiveSpace: false, isOnTargetScreen: false), .show)
    }

    func testToggleHidesWhenVisibleHere() {
        XCTAssertEqual(PanelPresentation.toggleAction(isVisible: true, isOnActiveSpace: true, isOnTargetScreen: true), .hide)
    }

    /// Regression: with the panel left on Desktop 1, the shortcut on Desktop 2 hid it instead of bringing it over.
    func testToggleBringsPanelOverFromAnotherSpace() {
        XCTAssertEqual(PanelPresentation.toggleAction(isVisible: true, isOnActiveSpace: false, isOnTargetScreen: true), .show)
    }

    func testToggleBringsPanelOverFromAnotherScreen() {
        XCTAssertEqual(PanelPresentation.toggleAction(isVisible: true, isOnActiveSpace: true, isOnTargetScreen: false), .show)
    }

    // MARK: - Hide lifecycle

    func testHideCompletes() {
        var state = PanelPresentation()
        state.show()
        let token = state.beginHide()
        XCTAssertNotNil(token)
        XCTAssertFalse(state.isVisible)
        XCTAssertTrue(state.finishHide(token!))
        XCTAssertEqual(state.phase, .hidden)
    }

    /// Regression: one outside click sends mouse-down and mouse-up, which used to start two hide animations.
    func testSecondHideWhileHidingIsIgnored() {
        var state = PanelPresentation()
        state.show()
        XCTAssertNotNil(state.beginHide())
        XCTAssertNil(state.beginHide())
    }

    /// Regression: a late hide completion used to order out a panel that had just been reopened.
    func testStaleHideCompletionDoesNotHideReopenedPanel() {
        var state = PanelPresentation()
        state.show()
        let stale = state.beginHide()!
        state.show()
        XCTAssertFalse(state.finishHide(stale))
        XCTAssertTrue(state.isVisible)
    }

    func testHideWhenAlreadyHiddenDoesNothing() {
        var state = PanelPresentation()
        XCTAssertNil(state.beginHide())
    }
}

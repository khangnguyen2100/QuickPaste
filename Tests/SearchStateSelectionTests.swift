import XCTest

@MainActor
final class SearchStateSelectionTests: XCTestCase {

    func testEnsureSelection_afterClear_selectsFirstItem() {
        let state = SearchState()
        state.select(5)
        state.selectedIndices = [3, 4, 5]

        state.clearSelection()
        state.ensureSelection(itemCount: 10)

        XCTAssertEqual(state.selectedIndex, 0)
        XCTAssertEqual(state.selectedIndices, [0])
        XCTAssertEqual(state.selectionAnchor, 0)
    }

    func testEnsureSelection_withoutClear_keepsClampedIndex() {
        let state = SearchState()
        state.select(5)

        state.ensureSelection(itemCount: 10)

        XCTAssertEqual(state.selectedIndex, 5)
        XCTAssertEqual(state.selectedIndices, [5])
    }
}

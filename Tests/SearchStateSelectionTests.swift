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

    // MARK: - Moving

    func testMoveSelectionStopsAtEnds() {
        let state = SearchState()
        state.select(0)
        state.moveSelection(by: -1, maxIndex: 2)
        XCTAssertEqual(state.selectedIndex, 0)
        state.select(2)
        state.moveSelection(by: 1, maxIndex: 2)
        XCTAssertEqual(state.selectedIndex, 2)
    }

    func testExtendingSelectionGrowsAndShrinksFromAnchor() {
        let state = SearchState()
        state.select(2)
        state.moveSelection(by: 1, maxIndex: 5, extend: true)
        state.moveSelection(by: 1, maxIndex: 5, extend: true)
        XCTAssertEqual(state.selectedIndices, [2, 3, 4])
        state.moveSelection(by: -1, maxIndex: 5, extend: true)
        XCTAssertEqual(state.selectedIndices, [2, 3])
    }

    func testMoveInEmptyListClearsSelection() {
        let state = SearchState()
        state.select(3)
        state.moveSelection(by: 1, maxIndex: -1)
        XCTAssertNil(state.selectedIndex)
        XCTAssertEqual(state.selectedIndices, [])
    }

    /// Regression: removing a pinboard clip moved the cursor but not the highlight.
    func testSelectNearestAfterDeletingKeepsCursorAndHighlightTogether() {
        let state = SearchState()
        state.select(4)
        state.selectNearest(to: 4, itemCount: 4)
        XCTAssertEqual(state.selectedIndex, 3)
        XCTAssertEqual(state.selectedIndices, [3])

        state.selectNearest(to: 0, itemCount: 0)
        XCTAssertNil(state.selectedIndex)
        XCTAssertEqual(state.selectedIndices, [])
    }

    // MARK: - Filtering

    private func item(_ text: String, type: ContentType = .plainText, app: String? = nil, daysAgo: Double = 0) -> ClipboardItem {
        let item = ClipboardItem(contentType: type, rawData: Data(), textContent: text, sourceAppName: app, contentHash: text)
        item.copiedAt = Date().addingTimeInterval(-daysAgo * 86_400)
        return item
    }

    func testFilterMatchesTextAppAndTitle() {
        let state = SearchState()
        let titled = item("zzz")
        titled.userTitle = "Invoice"
        let items = [item("my invoice"), item("abc", app: "Invoicer"), titled, item("nothing")]
        state.debouncedSearchText = "INVOICE"
        XCTAssertEqual(state.filteredItems(from: items).count, 3)
    }

    func testFilterByTypeAndDate() {
        let state = SearchState()
        let items = [item("a"), item("b", type: .url), item("c", type: .url, daysAgo: 60)]
        state.toggleContentType(.url)
        XCTAssertEqual(state.filteredItems(from: items).map(\.textContent), ["b", "c"])
        state.dateFilter = .thisMonth
        XCTAssertEqual(state.filteredItems(from: items).map(\.textContent), ["b"])
    }

    func testResetClearsEverything() {
        let state = SearchState()
        state.updateSearch("abc")
        state.toggleContentType(.image)
        state.dateFilter = .today
        state.select(1)
        state.reset()
        XCTAssertFalse(state.isActive)
        XCTAssertNil(state.selectedIndex)
    }

    /// Regression: the search field re-sends its text when it loses focus, which left nothing selected to paste.
    func testResendingTheSameTextKeepsSelection() {
        let state = SearchState()
        state.updateSearch("abc")
        state.select(2)
        state.updateSearch("abc")
        XCTAssertEqual(state.selectedIndices, [2])
    }

    func testSearchIsDebounced() async throws {
        let state = SearchState()
        state.updateSearch("a")
        state.updateSearch("ab")
        XCTAssertEqual(state.debouncedSearchText, "")
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(state.debouncedSearchText, "ab")
    }
}

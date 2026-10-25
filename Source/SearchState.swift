import SwiftUI

@MainActor
@Observable
final class SearchState {
    var searchText: String = ""
    var debouncedSearchText: String = ""
    var selectedContentTypes: Set<ContentType> = []
    var dateFilter: DateFilter = .all
    var selectedIndex: Int? = nil
    var selectionAnchor: Int? = nil
    var selectedIndices: Set<Int> = []
    var searchFocusToken: Int = 0

    private var debounceTask: Task<Void, Never>?

    enum DateFilter: String, CaseIterable, Sendable {
        case all = "All"
        case today = "Today"
        case thisWeek = "This Week"
        case thisMonth = "This Month"

        var startDate: Date? {
            let calendar = Calendar.current
            switch self {
            case .all: return nil
            case .today: return calendar.startOfDay(for: Date())
            case .thisWeek:
                return calendar.date(from: calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: Date()))
            case .thisMonth:
                return calendar.date(from: calendar.dateComponents([.year, .month], from: Date()))
            }
        }
    }

    var isActive: Bool {
        !searchText.isEmpty || !selectedContentTypes.isEmpty || dateFilter != .all
    }

    func updateSearch(_ text: String) {
        searchText = text
        clearSelection()
        debounceTask?.cancel()
        debounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            debouncedSearchText = text
        }
    }

    /// Appends a typed character to the search query and requests focus when the search field isn't focused
    func beginSearch(with character: String) {
        updateSearch(searchText + character)
        searchFocusToken += 1
    }

    func reset() {
        searchText = ""
        debouncedSearchText = ""
        selectedContentTypes = []
        dateFilter = .all
        clearSelection()
        debounceTask?.cancel()
    }

    func clearSearch() {
        searchText = ""
        debouncedSearchText = ""
        clearSelection()
        debounceTask?.cancel()
    }

    func toggleContentType(_ type: ContentType) {
        if selectedContentTypes.contains(type) {
            selectedContentTypes.remove(type)
        } else {
            selectedContentTypes.insert(type)
        }
        clearSelection()
    }

    private func clearSelection() {
        selectedIndex = nil
        selectionAnchor = nil
        selectedIndices = []
    }

    func filteredItems(from items: [ClipboardItem]) -> [ClipboardItem] {
        let startDate = dateFilter.startDate
        let contentTypes = selectedContentTypes
        let query = debouncedSearchText

        guard startDate != nil || !contentTypes.isEmpty || !query.isEmpty else {
            return items
        }

        return items.filter { item in
            if let startDate, item.copiedAt < startDate {
                return false
            }

            if !contentTypes.isEmpty, !contentTypes.contains(item.contentType) {
                return false
            }

            if !query.isEmpty {
                return item.matchesSearchQuery(query)
            }

            return true
        }
    }

    func isSelected(_ index: Int) -> Bool {
        selectedIndices.contains(index)
    }

    func select(_ index: Int) {
        selectedIndex = index
        selectionAnchor = index
        selectedIndices = [index]
    }

    func moveSelection(by offset: Int, maxIndex: Int, extend: Bool = false) {
        guard maxIndex >= 0 else {
            selectedIndex = nil
            selectionAnchor = nil
            selectedIndices = []
            return
        }

        let current = selectedIndex ?? 0
        let next = max(0, min(current + offset, maxIndex))
        selectedIndex = next

        if extend {
            let anchor = selectionAnchor ?? current
            selectionAnchor = anchor
            selectedIndices = Set(min(anchor, next)...max(anchor, next))
        } else {
            selectionAnchor = next
            selectedIndices = [next]
        }
    }

    func ensureSelection(itemCount: Int) {
        guard itemCount > 0 else {
            selectedIndex = nil
            selectionAnchor = nil
            selectedIndices = []
            return
        }

        let clampedCursor = max(0, min(selectedIndex ?? 0, itemCount - 1))
        selectedIndex = clampedCursor

        let clampedSelection = selectedIndices.filter { $0 < itemCount }
        if clampedSelection.isEmpty {
            selectionAnchor = clampedCursor
            selectedIndices = [clampedCursor]
        } else {
            selectedIndices = clampedSelection
            if let anchor = selectionAnchor, anchor >= itemCount {
                selectionAnchor = clampedCursor
            }
        }
    }
}

private extension ClipboardItem {
    func matchesSearchQuery(_ query: String) -> Bool {
        textContent?.localizedCaseInsensitiveContains(query) == true ||
        sourceAppName?.localizedCaseInsensitiveContains(query) == true ||
        userTitle?.localizedCaseInsensitiveContains(query) == true
    }
}

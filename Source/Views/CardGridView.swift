import SwiftUI
import SwiftData

/// The History tab.
struct CardGridView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Query(filter: #Predicate<ClipboardItem> { $0.isInHistory == true }, sort: \ClipboardItem.copiedAt, order: .reverse)
    private var items: [ClipboardItem]
    @Query(sort: \Pinboard.displayOrder)
    private var pinboards: [Pinboard]

    @State private var filteredItems: [ClipboardItem] = []

    private var searchState: SearchState { appState.searchState }

    var body: some View {
        Group {
            if !filteredItems.isEmpty {
                CardStrip(elements: filteredItems, selectedIndex: searchState.selectedIndex) { index, item, size in
                    ClipboardCardView(
                        item: item,
                        isSelected: searchState.isSelected(index),
                        searchText: searchState.debouncedSearchText,
                        size: size,
                        pinboards: pinboards,
                        onSelect: { searchState.select(index) },
                        onPaste: { appState.performPaste([item]) },
                        onDelete: { delete([item], selecting: index) }
                    )
                }
            } else if searchState.isActive {
                PanelEmptyState.noResults
            } else {
                PanelEmptyState(
                    title: "Copy anything",
                    systemImage: "clipboard",
                    message: "Your clipboard history will appear here"
                )
            }
        }
        .onAppear { refresh() }
        .onChange(of: items) { refresh() }
        .onChange(of: appState.selectedTab) { refresh() }
        .onChange(of: appState.panelPresentationID) { refresh() }
        .onChange(of: searchState.filter) { refresh() }
        .onChange(of: searchState.searchText) {
            // Editing clears the selection, but the filter may end up unchanged (type, then quickly press Escape).
            guard isActiveTab else { return }
            searchState.ensureSelection(itemCount: filteredItems.count)
        }
        .onChange(of: appState.deleteRequestID) { deleteSelection() }
    }

    /// This view stays mounted behind pinboards, so everything here must check which tab is showing.
    private var isActiveTab: Bool { appState.selectedTab == .history }

    private func refresh() {
        guard isActiveTab else { return }
        filteredItems = searchState.filteredItems(from: items)
        appState.currentFilteredItems = filteredItems
        searchState.ensureSelection(itemCount: filteredItems.count)
    }

    private func deleteSelection() {
        guard isActiveTab else { return }
        let indices = searchState.selectedIndices.filter(filteredItems.indices.contains).sorted()
        guard let first = indices.first else { return }
        delete(indices.map { filteredItems[$0] }, selecting: first)
    }

    private func delete(_ deleted: [ClipboardItem], selecting index: Int) {
        let remaining = filteredItems.count - deleted.count
        ClipStore.deleteHistoryItems(deleted, in: modelContext)
        searchState.selectNearest(to: index, itemCount: remaining)
    }
}

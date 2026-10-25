import SwiftUI
import SwiftData

struct CardGridView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ClipboardItem.copiedAt, order: .reverse)
    private var items: [ClipboardItem]
    @Query(sort: \Pinboard.displayOrder)
    private var pinboards: [Pinboard]

    @State private var filteredItems: [ClipboardItem] = []

    var body: some View {
        Group {
            if filteredItems.isEmpty {
                PanelEmptyState(
                    title: appState.searchState.isActive ? "No Results" : "Copy anything",
                    systemImage: appState.searchState.isActive ? "magnifyingglass" : "clipboard",
                    message: appState.searchState.isActive
                        ? "Try a different search or filter"
                        : "Your clipboard history will appear here"
                )
            } else {
                GeometryReader { geo in
                    let cardH = min(max(geo.size.height - 26, 164), 188)
                    let cardW = min(max(cardH * 1.16, 206), 228)
                    let rows = [GridItem(.fixed(cardH), spacing: 10)]

                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHGrid(rows: rows, spacing: 8) {
                                ForEach(filteredItems.indices, id: \.self) { index in
                                    let item = filteredItems[index]
                                    ClipboardCardView(
                                        item: item,
                                        isSelected: appState.searchState.isSelected(index),
                                        searchText: appState.searchState.debouncedSearchText,
                                        cardWidth: cardW,
                                        cardHeight: cardH,
                                        pinboards: pinboards,
                                        onSelect: { _ in
                                            appState.searchState.select(index)
                                        },
                                        onPaste: { selected in
                                            appState.performPaste(selected)
                                        },
                                        onDelete: {
                                            restoreSelectionAfterDeletingItem(at: index)
                                        }
                                    )
                                    .id(item.id)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                        }
                        .onChange(of: appState.searchState.selectedIndex) { _, newIndex in
                            if let idx = newIndex, idx < filteredItems.count {
                                withAnimation(.easeOut(duration: 0.15)) {
                                    proxy.scrollTo(filteredItems[idx].id, anchor: .center)
                                }
                            }
                        }
                    }
                }
            }
        }
        .onChange(of: items) { _, newItems in
            if appState.selectedTab == .history {
                updateFilteredItems(from: newItems)
            }
        }
        .onChange(of: appState.selectedTab) { _, newTab in
            if newTab == .history {
                updateFilteredItems(from: items)
            }
        }
        .onChange(of: appState.panelPresentationID) { _, _ in
            if appState.selectedTab == .history {
                updateFilteredItems(from: items)
            }
        }
        .onChange(of: appState.searchState.debouncedSearchText) { _, _ in
            if appState.selectedTab == .history {
                updateFilteredItems(from: items)
            }
        }
        .onChange(of: appState.searchState.selectedContentTypes) { _, _ in
            if appState.selectedTab == .history {
                updateFilteredItems(from: items)
            }
        }
        .onChange(of: appState.searchState.dateFilter) { _, _ in
            if appState.selectedTab == .history {
                updateFilteredItems(from: items)
            }
        }
        .onChange(of: appState.deleteRequestID) { _, _ in
            if appState.selectedTab == .history {
                deleteSelectedItems()
            }
        }
        .onAppear {
            updateFilteredItems(from: items)
        }
    }

    private func updateFilteredItems(from sourceItems: [ClipboardItem]) {
        let updated = appState.searchState.filteredItems(from: sourceItems)
        filteredItems = updated
        appState.currentFilteredItems = updated
        if !appState.searchState.isActive {
            appState.panelController.resizeToContentItemCount(updated.count)
        }
        appState.searchState.ensureSelection(itemCount: updated.count)
    }

    private func restoreSelectionAfterDeletingItem(at deletedIndex: Int) {
        let remainingCount = max(filteredItems.count - 1, 0)
        guard remainingCount > 0 else {
            appState.searchState.select(0)
            appState.searchState.selectedIndex = nil
            appState.searchState.selectedIndices = []
            return
        }

        appState.searchState.select(min(deletedIndex, remainingCount - 1))
    }

    private func deleteSelectedItems() {
        let indices = appState.searchState.selectedIndices.sorted()
        let itemsToDelete = indices.compactMap { $0 < filteredItems.count ? filteredItems[$0] : nil }
        guard !itemsToDelete.isEmpty else { return }

        let minIndex = indices.first ?? 0
        for item in itemsToDelete {
            deleteItem(item)
        }
        try? modelContext.save()

        let remainingCount = max(filteredItems.count - itemsToDelete.count, 0)
        if remainingCount > 0 {
            appState.searchState.select(min(minIndex, remainingCount - 1))
        } else {
            appState.searchState.selectedIndex = nil
            appState.searchState.selectionAnchor = nil
            appState.searchState.selectedIndices = []
        }
    }

    private func deleteItem(_ item: ClipboardItem) {
        let itemId = item.id
        let descriptor = FetchDescriptor<PinboardEntry>(
            predicate: #Predicate { $0.clipboardItem?.id == itemId }
        )
        if let entries = try? modelContext.fetch(descriptor) {
            for entry in entries {
                modelContext.delete(entry)
            }
        }
        modelContext.delete(item)
    }
}

struct PanelEmptyState: View {
    let title: String
    let systemImage: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 30, weight: .regular))
                .foregroundStyle(.tertiary)

            VStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.78))

                Text(message)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

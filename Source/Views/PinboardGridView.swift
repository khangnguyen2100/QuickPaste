import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct PinboardGridView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext

    let pinboardId: UUID

    @Query(sort: \Pinboard.displayOrder) private var allPinboards: [Pinboard]

    @State private var orderedEntries: [PinboardEntry] = []
    @State private var visibleEntries: [PinboardEntry] = []
    @State private var draggingEntry: PinboardEntry?

    private var pinboard: Pinboard? {
        allPinboards.first { $0.id == pinboardId }
    }

    var body: some View {
        Group {
            if visibleEntries.isEmpty {
                if appState.searchState.isActive {
                    PanelEmptyState(
                        title: "No Results",
                        systemImage: "magnifyingglass",
                        message: "Try a different search or filter"
                    )
                } else {
                    PanelEmptyState(
                        title: "Empty Pinboard",
                        systemImage: "pin.slash",
                        message: "Drag clips here or use the card menu"
                    )
                }
            } else {
                GeometryReader { geo in
                    let cardH = min(max(geo.size.height - 26, 164), 188)
                    let cardW = min(max(cardH * 1.16, 206), 228)
                    let rows = [GridItem(.fixed(cardH), spacing: 10)]

                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: true) {
                            LazyHGrid(rows: rows, spacing: 8) {
                                ForEach(Array(visibleEntries.enumerated()), id: \.element.id) { index, entry in
                                    if let item = entry.clipboardItem {
                                        cardView(
                                            entry: entry,
                                            item: item,
                                            index: index,
                                            cardWidth: cardW,
                                            cardHeight: cardH
                                        )
                                        .id(entry.id)
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                        }
                        .onChange(of: appState.searchState.selectedIndex) { _, newIndex in
                            if let idx = newIndex, idx < visibleEntries.count {
                                withAnimation(.easeOut(duration: 0.15)) {
                                    proxy.scrollTo(visibleEntries[idx].id, anchor: .center)
                                }
                            }
                        }
                    }
                }
            }
        }
        .onAppear { syncEntries() }
        .onChange(of: pinboard?.entries.count) { _, _ in syncEntries() }
        .onChange(of: appState.panelPresentationID) { _, _ in
            if appState.selectedTab == .pinboard(pinboardId) {
                syncEntries()
            }
        }
        .onChange(of: appState.searchState.debouncedSearchText) { _, _ in updateVisibleEntries() }
        .onChange(of: appState.searchState.selectedContentTypes) { _, _ in updateVisibleEntries() }
        .onChange(of: appState.searchState.dateFilter) { _, _ in updateVisibleEntries() }
        .onChange(of: appState.deleteRequestID) { _, _ in
            if appState.selectedTab == .pinboard(pinboardId) {
                removeSelectedEntries()
            }
        }
    }

    @ViewBuilder
    private func cardView(entry: PinboardEntry, item: ClipboardItem, index: Int, cardWidth: CGFloat, cardHeight: CGFloat) -> some View {
        let isDragging = draggingEntry?.id == entry.id

        ClipboardCardView(
            item: item,
            isSelected: appState.searchState.isSelected(index),
            searchText: appState.searchState.debouncedSearchText,
            cardWidth: cardWidth,
            cardHeight: cardHeight,
            pinboards: allPinboards,
            enableDrag: false,
            showsManagementMenu: false,
            onSelect: { _ in
                appState.searchState.select(index)
            },
            onPaste: { selected in
                appState.performPaste(selected)
            }
        )
        .opacity(isDragging ? 0.3 : 1.0)
        .scaleEffect(isDragging ? 0.95 : 1.0)
        .animation(.easeInOut(duration: 0.15), value: isDragging)
        .onDrag {
            draggingEntry = entry
            return item.dragProvider()
        }
        .onDrop(of: [.text], delegate: ReorderDropDelegate(
            target: entry,
            orderedEntries: $orderedEntries,
            visibleEntries: $visibleEntries,
            draggingEntry: $draggingEntry,
            commitOrder: commitOrder
        ))
        .contextMenu {
            Button("Paste") {
                appState.performPaste(item)
            }
            Divider()
            Button("Remove from Pinboard", role: .destructive) {
                removeEntry(entry)
            }
        }
    }

    private func syncEntries() {
        let current = (pinboard?.entries ?? [])
            .filter { !$0.isDeleted && $0.clipboardItem != nil }
            .sorted { $0.displayOrder < $1.displayOrder }
        if orderedEntries.map(\.id) != current.map(\.id) {
            orderedEntries = current
        }
        updateVisibleEntries()
    }

    private func updateVisibleEntries() {
        let items = orderedEntries.compactMap(\.clipboardItem)
        let filtered = appState.searchState.filteredItems(from: items)
        let filteredIds = Set(filtered.map(\.id))
        visibleEntries = orderedEntries.filter { entry in
            guard let item = entry.clipboardItem else { return false }
            return filteredIds.contains(item.id)
        }

        appState.currentFilteredItems = visibleEntries.compactMap(\.clipboardItem)
        if !appState.searchState.isActive {
            appState.panelController.resizeToContentItemCount(visibleEntries.count)
        }
        appState.searchState.ensureSelection(itemCount: visibleEntries.count)
    }

    private func commitOrder() {
        for (index, entry) in orderedEntries.enumerated() {
            entry.displayOrder = index
        }
        try? modelContext.save()
    }

    private func removeSelectedEntries() {
        let indices = appState.searchState.selectedIndices.sorted()
        let entriesToRemove = indices.compactMap { $0 < visibleEntries.count ? visibleEntries[$0] : nil }
        guard !entriesToRemove.isEmpty else { return }

        let minIndex = indices.first ?? 0
        let removeIds = Set(entriesToRemove.map(\.id))
        orderedEntries.removeAll { removeIds.contains($0.id) }
        if let preview = appState.previewItem, entriesToRemove.contains(where: { $0.clipboardItem?.id == preview.id }) {
            appState.selectForPreview(nil)
        }
        ClipStore.removeEntries(entriesToRemove, in: modelContext)
        commitOrder()
        updateVisibleEntries()
        if visibleEntries.isEmpty {
            appState.searchState.selectedIndex = nil
            appState.searchState.selectionAnchor = nil
            appState.searchState.selectedIndices = []
        } else {
            appState.searchState.select(min(minIndex, visibleEntries.count - 1))
        }
        try? modelContext.save()
    }

    private func removeEntry(_ entry: PinboardEntry) {
        let removedIndex = visibleEntries.firstIndex { $0.id == entry.id } ?? appState.searchState.selectedIndex ?? 0
        orderedEntries.removeAll { $0.id == entry.id }
        if let preview = appState.previewItem, entry.clipboardItem?.id == preview.id {
            appState.selectForPreview(nil)
        }
        ClipStore.removeEntries([entry], in: modelContext)
        commitOrder()
        updateVisibleEntries()
        if !visibleEntries.isEmpty {
            appState.searchState.selectedIndex = min(removedIndex, visibleEntries.count - 1)
        }
        try? modelContext.save()
    }
}

// MARK: - DropDelegate

private struct ReorderDropDelegate: DropDelegate {
    let target: PinboardEntry
    @Binding var orderedEntries: [PinboardEntry]
    @Binding var visibleEntries: [PinboardEntry]
    @Binding var draggingEntry: PinboardEntry?
    let commitOrder: () -> Void

    func dropEntered(info: DropInfo) {
        guard let source = draggingEntry, source.id != target.id else { return }
        guard let sourceIndex = orderedEntries.firstIndex(where: { $0.id == source.id }),
              let destIndex = orderedEntries.firstIndex(where: { $0.id == target.id }) else { return }

        withAnimation(.easeInOut(duration: 0.2)) {
            orderedEntries.move(
                fromOffsets: IndexSet(integer: sourceIndex),
                toOffset: destIndex > sourceIndex ? destIndex + 1 : destIndex
            )
            moveInVisible(sourceId: source.id, targetId: target.id)
        }
    }

    /// The grid renders `visibleEntries`, so mirror the move there to reflect it live.
    private func moveInVisible(sourceId: UUID, targetId: UUID) {
        guard let from = visibleEntries.firstIndex(where: { $0.id == sourceId }),
              let to = visibleEntries.firstIndex(where: { $0.id == targetId }) else { return }
        visibleEntries.move(
            fromOffsets: IndexSet(integer: from),
            toOffset: to > from ? to + 1 : to
        )
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        commitOrder()
        draggingEntry = nil
        return true
    }

    func dropExited(info: DropInfo) {
        // keep current order
    }

    func validateDrop(info: DropInfo) -> Bool {
        draggingEntry != nil
    }
}

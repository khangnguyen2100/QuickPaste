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

    private var searchState: SearchState { appState.searchState }

    var body: some View {
        Group {
            if !visibleEntries.isEmpty {
                CardStrip(
                    elements: visibleEntries,
                    selectedIndex: searchState.selectedIndex,
                    showsIndicators: true
                ) { index, entry, size in
                    if let item = entry.clipboardItem {
                        cardView(entry: entry, item: item, index: index, size: size)
                    }
                }
            } else if searchState.isActive {
                PanelEmptyState.noResults
            } else {
                PanelEmptyState(
                    title: "Empty Pinboard",
                    systemImage: "pin.slash",
                    message: "Drag clips here or use the card menu"
                )
            }
        }
        .onAppear { syncEntries() }
        .onChange(of: pinboard?.entries.count) { syncEntries() }
        .onChange(of: searchState.filter) { updateVisibleEntries() }
        .onChange(of: searchState.searchText) {
            searchState.ensureSelection(itemCount: visibleEntries.count)
        }
        .onChange(of: appState.deleteRequestID) { removeSelection() }
    }

    @ViewBuilder
    private func cardView(entry: PinboardEntry, item: ClipboardItem, index: Int, size: CGSize) -> some View {
        let isDragging = draggingEntry?.id == entry.id

        ClipboardCardView(
            item: item,
            isSelected: searchState.isSelected(index),
            searchText: searchState.debouncedSearchText,
            size: size,
            isManaged: false,
            onSelect: { searchState.select(index) },
            onPaste: { appState.performPaste([item]) }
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
                appState.performPaste([item])
            }
            Divider()
            Button("Remove from Pinboard", role: .destructive) {
                remove([entry], selecting: index)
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
        let filteredIds = Set(searchState.filteredItems(from: items).map(\.id))
        visibleEntries = orderedEntries.filter { entry in
            entry.clipboardItem.map { filteredIds.contains($0.id) } ?? false
        }

        appState.currentFilteredItems = visibleEntries.compactMap(\.clipboardItem)
        searchState.ensureSelection(itemCount: visibleEntries.count)
    }

    private func commitOrder() {
        for (index, entry) in orderedEntries.enumerated() {
            entry.displayOrder = index
        }
        try? modelContext.save()
    }

    private func removeSelection() {
        guard appState.selectedTab == .pinboard(pinboardId) else { return }
        let indices = searchState.selectedIndices.filter(visibleEntries.indices.contains).sorted()
        guard let first = indices.first else { return }
        remove(indices.map { visibleEntries[$0] }, selecting: first)
    }

    private func remove(_ entries: [PinboardEntry], selecting index: Int) {
        let removedIds = Set(entries.map(\.id))
        orderedEntries.removeAll { removedIds.contains($0.id) }
        ClipStore.removeEntries(entries, in: modelContext)
        commitOrder()
        updateVisibleEntries()
        searchState.selectNearest(to: index, itemCount: visibleEntries.count)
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

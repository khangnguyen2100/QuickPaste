import Foundation
import SwiftData

@MainActor
enum ClipStore {

    enum PinboardAddResult: Equatable {
        case added
        case alreadyAdded
    }

    nonisolated static func recentHistoryDescriptor(limit: Int) -> FetchDescriptor<ClipboardItem> {
        var descriptor = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.isInHistory == true },
            sortBy: [SortDescriptor(\.copiedAt, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        return descriptor
    }

    static func item(withId id: UUID, in context: ModelContext) -> ClipboardItem? {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    static func historyCount(in context: ModelContext) -> Int {
        let descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.isInHistory == true })
        return (try? context.fetchCount(descriptor)) ?? 0
    }

    static func copy(of item: ClipboardItem, inHistory: Bool, copiedAt: Date? = nil) -> ClipboardItem {
        let copy = ClipboardItem(
            contentType: item.contentType,
            rawData: item.rawData,
            textContent: item.textContent,
            thumbnailData: item.thumbnailData,
            sourceAppName: item.sourceAppName,
            sourceAppBundleId: item.sourceAppBundleId,
            contentHash: item.contentHash,
            isInHistory: inHistory
        )
        copy.copiedAt = copiedAt ?? item.copiedAt
        copy.userTitle = item.userTitle
        copy.isPinned = !inHistory
        return copy
    }

    // MARK: - Pinboard

    @discardableResult
    static func createPinboard(named name: String, in context: ModelContext) -> Pinboard {
        let existing = (try? context.fetch(FetchDescriptor<Pinboard>())) ?? []
        let pinboard = Pinboard(name: name, displayOrder: (existing.map(\.displayOrder).max() ?? -1) + 1)
        context.insert(pinboard)
        try? context.save()
        return pinboard
    }

    static func pinboard(_ pinboard: Pinboard, containsContentHash hash: String) -> Bool {
        pinboard.entries.contains { !$0.isDeleted && $0.clipboardItem?.contentHash == hash }
    }

    @discardableResult
    static func add(_ item: ClipboardItem, to pinboard: Pinboard, in context: ModelContext) -> PinboardAddResult {
        guard !self.pinboard(pinboard, containsContentHash: item.contentHash) else { return .alreadyAdded }

        let nextOrder = (pinboard.entries.map(\.displayOrder).max() ?? -1) + 1
        let pinned = copy(of: item, inHistory: false)
        context.insert(pinned)
        context.insert(PinboardEntry(clipboardItem: pinned, pinboard: pinboard, displayOrder: nextOrder))
        try? context.save()
        return .added
    }

    static func removeEntries(_ entries: [PinboardEntry], in context: ModelContext) {
        entries.forEach { deleteEntryAndOwnedClip($0, in: context) }
        try? context.save()
    }

    static func deletePinboard(_ pinboard: Pinboard, in context: ModelContext) {
        Array(pinboard.entries).forEach { deleteEntryAndOwnedClip($0, in: context) }
        context.delete(pinboard)
        try? context.save()
    }

    private static func deleteEntryAndOwnedClip(_ entry: PinboardEntry, in context: ModelContext) {
        if let item = entry.clipboardItem, !item.isInHistory {
            context.delete(item)
        }
        context.delete(entry)
    }

    // MARK: - History

    /// Copying the same content again within this window doesn't create a second clip.
    static let duplicateWindow: TimeInterval = 10

    /// Returns false when the same content was already captured moments ago.
    @discardableResult
    static func insert(_ capture: ClipCapture, in context: ModelContext) -> Bool {
        let hash = capture.contentHash
        let since = capture.capturedAt.addingTimeInterval(-duplicateWindow)
        let duplicates = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.isInHistory == true && $0.contentHash == hash && $0.copiedAt > since }
        )
        guard ((try? context.fetchCount(duplicates)) ?? 0) == 0 else { return false }

        let item = ClipboardItem(
            contentType: capture.content.contentType,
            rawData: capture.content.rawData,
            textContent: capture.content.textContent,
            thumbnailData: capture.thumbnailData,
            sourceAppName: capture.sourceAppName,
            sourceAppBundleId: capture.sourceAppBundleId,
            contentHash: hash
        )
        item.copiedAt = capture.capturedAt
        context.insert(item)
        try? context.save()
        return true
    }

    static func deleteHistoryItems(_ items: [ClipboardItem], in context: ModelContext) {
        for item in items where item.isInHistory {
            context.delete(item)
        }
        try? context.save()
    }

    @discardableResult
    static func clearHistory(in context: ModelContext) -> Int {
        let descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.isInHistory == true })
        let items = (try? context.fetch(descriptor)) ?? []
        for item in items {
            context.delete(item)
        }
        try? context.save()
        return items.count
    }

    @discardableResult
    static func purgeHistory(olderThan cutoff: Date, in context: ModelContext) -> Int {
        let descriptor = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.isInHistory == true && $0.copiedAt < cutoff }
        )
        let expired = (try? context.fetch(descriptor)) ?? []
        guard !expired.isEmpty else { return 0 }
        for item in expired {
            context.delete(item)
        }
        try? context.save()
        return expired.count
    }

    /// Moves pasted clips to the top of History. Pinboard clips reuse a history item with the same content or get a new history copy.
    static func recordPaste(_ items: [ClipboardItem], in context: ModelContext, now: Date = Date()) {
        for (offset, item) in items.enumerated() {
            let stamp = now.addingTimeInterval(Double(offset) * 0.001)
            if item.isInHistory {
                item.copiedAt = stamp
            } else if let existing = newestHistoryItem(withContentHash: item.contentHash, in: context) {
                existing.copiedAt = stamp
            } else {
                context.insert(copy(of: item, inHistory: true, copiedAt: stamp))
            }
        }
        try? context.save()
    }

    private static func newestHistoryItem(withContentHash hash: String, in context: ModelContext) -> ClipboardItem? {
        var descriptor = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.isInHistory == true && $0.contentHash == hash },
            sortBy: [SortDescriptor(\.copiedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    // MARK: - Migration

    /// Gives every pinboard entry that still points at a history item its own copy. Safe to run on every launch.
    @discardableResult
    static func detachSharedPinboardClips(in context: ModelContext) -> Int {
        let entries = (try? context.fetch(FetchDescriptor<PinboardEntry>())) ?? []
        var detached = 0
        for entry in entries {
            guard let item = entry.clipboardItem, item.isInHistory else { continue }
            let pinned = copy(of: item, inHistory: false)
            context.insert(pinned)
            entry.clipboardItem = pinned
            detached += 1
        }
        if detached > 0 {
            try? context.save()
        }
        return detached
    }
}

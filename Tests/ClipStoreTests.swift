import XCTest
import SwiftData

@MainActor
final class ClipStoreTests: XCTestCase {

    private var container: ModelContainer?

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: ClipboardItem.self, Pinboard.self, PinboardEntry.self, ExcludedApp.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        self.container = container
        return container.mainContext
    }

    @discardableResult
    private func makeItem(_ text: String, copiedAt: Date = Date(), in context: ModelContext) -> ClipboardItem {
        let item = ClipboardItem(
            contentType: .plainText,
            rawData: Data(text.utf8),
            textContent: text,
            contentHash: text
        )
        item.copiedAt = copiedAt
        context.insert(item)
        try? context.save()
        return item
    }

    private func makePinboard(in context: ModelContext) -> Pinboard {
        let pinboard = Pinboard(name: "Board")
        context.insert(pinboard)
        try? context.save()
        return pinboard
    }

    private func historyTexts(in context: ModelContext) throws -> [String] {
        try context.fetch(ClipStore.recentHistoryDescriptor(limit: 100)).compactMap(\.textContent)
    }

    private func entries(in context: ModelContext) throws -> [PinboardEntry] {
        try context.fetch(FetchDescriptor<PinboardEntry>())
    }

    private func allItems(in context: ModelContext) throws -> [ClipboardItem] {
        try context.fetch(FetchDescriptor<ClipboardItem>())
    }

    // MARK: - Add

    func testAddCreatesIndependentPinboardCopy() throws {
        let context = try makeContext()
        let item = makeItem("hello", in: context)
        let pinboard = makePinboard(in: context)

        XCTAssertEqual(ClipStore.add(item, to: pinboard, in: context), .added)

        let entry = try XCTUnwrap(entries(in: context).first)
        let pinned = try XCTUnwrap(entry.clipboardItem)
        XCTAssertNotEqual(pinned.id, item.id)
        XCTAssertFalse(pinned.isInHistory)
        XCTAssertEqual(pinned.textContent, "hello")
        XCTAssertEqual(pinned.contentHash, item.contentHash)
        XCTAssertEqual(try historyTexts(in: context), ["hello"])
    }

    func testCopiesMarkIsPinnedForV1Compatibility() throws {
        let context = try makeContext()
        let item = makeItem("compat", in: context)
        let pinboard = makePinboard(in: context)
        ClipStore.add(item, to: pinboard, in: context)
        ClipStore.deleteHistoryItems([item], in: context)
        let pinned = try XCTUnwrap(entries(in: context).first?.clipboardItem)

        ClipStore.recordPaste([pinned], in: context)

        let historyCopy = try XCTUnwrap(context.fetch(ClipStore.recentHistoryDescriptor(limit: 1)).first)
        XCTAssertTrue(pinned.isPinned)
        XCTAssertFalse(historyCopy.isPinned)
    }

    func testAddRejectsSameContentInSamePinboard() throws {
        let context = try makeContext()
        let item = makeItem("dup", in: context)
        let pinboard = makePinboard(in: context)

        XCTAssertEqual(ClipStore.add(item, to: pinboard, in: context), .added)
        XCTAssertEqual(ClipStore.add(item, to: pinboard, in: context), .alreadyAdded)
        XCTAssertEqual(try entries(in: context).count, 1)
    }

    // MARK: - Independence

    func testDeleteHistoryItemKeepsPinboardCopy() throws {
        let context = try makeContext()
        let item = makeItem("keep me", in: context)
        let pinboard = makePinboard(in: context)
        ClipStore.add(item, to: pinboard, in: context)

        ClipStore.deleteHistoryItems([item], in: context)

        XCTAssertEqual(try historyTexts(in: context), [])
        XCTAssertEqual(try entries(in: context).compactMap { $0.clipboardItem?.textContent }, ["keep me"])
    }

    func testClearHistoryKeepsPinboardCopies() throws {
        let context = try makeContext()
        let pinnedSource = makeItem("pinned", in: context)
        makeItem("plain", in: context)
        let pinboard = makePinboard(in: context)
        ClipStore.add(pinnedSource, to: pinboard, in: context)

        XCTAssertEqual(ClipStore.clearHistory(in: context), 2)

        XCTAssertEqual(try historyTexts(in: context), [])
        XCTAssertEqual(try entries(in: context).compactMap { $0.clipboardItem?.textContent }, ["pinned"])
    }

    func testRemoveEntryDeletesOnlyItsCopy() throws {
        let context = try makeContext()
        let item = makeItem("x", in: context)
        let pinboard = makePinboard(in: context)
        ClipStore.add(item, to: pinboard, in: context)

        ClipStore.removeEntries(try entries(in: context), in: context)

        XCTAssertEqual(try entries(in: context).count, 0)
        XCTAssertEqual(try allItems(in: context).count, 1)
        XCTAssertEqual(try historyTexts(in: context), ["x"])
    }

    func testDeletePinboardKeepsHistory() throws {
        let context = try makeContext()
        let item = makeItem("x", in: context)
        let pinboard = makePinboard(in: context)
        ClipStore.add(item, to: pinboard, in: context)

        ClipStore.deletePinboard(pinboard, in: context)

        XCTAssertEqual(try context.fetch(FetchDescriptor<Pinboard>()).count, 0)
        XCTAssertEqual(try allItems(in: context).count, 1)
        XCTAssertEqual(try historyTexts(in: context), ["x"])
    }

    // MARK: - Paste

    func testRecordPasteOfPinboardClipInsertsHistoryCopy() throws {
        let context = try makeContext()
        let item = makeItem("a", in: context)
        let pinboard = makePinboard(in: context)
        ClipStore.add(item, to: pinboard, in: context)
        ClipStore.deleteHistoryItems([item], in: context)
        let pinned = try XCTUnwrap(entries(in: context).first?.clipboardItem)
        let now = Date(timeIntervalSince1970: 2_000_000_000)

        ClipStore.recordPaste([pinned], in: context, now: now)

        let history = try context.fetch(ClipStore.recentHistoryDescriptor(limit: 100))
        XCTAssertEqual(history.count, 1)
        XCTAssertNotEqual(history.first?.id, pinned.id)
        XCTAssertEqual(history.first?.textContent, "a")
        XCTAssertEqual(history.first?.copiedAt, now)
        XCTAssertFalse(pinned.isInHistory)
    }

    func testRecordPasteOfPinboardClipBumpsExistingHistoryItem() throws {
        let context = try makeContext()
        let original = makeItem("a", copiedAt: Date().addingTimeInterval(-86_400), in: context)
        makeItem("b", copiedAt: Date().addingTimeInterval(-3_600), in: context)
        let pinboard = makePinboard(in: context)
        ClipStore.add(original, to: pinboard, in: context)
        let pinned = try XCTUnwrap(entries(in: context).first?.clipboardItem)

        ClipStore.recordPaste([pinned], in: context)

        let history = try context.fetch(ClipStore.recentHistoryDescriptor(limit: 100))
        XCTAssertEqual(history.compactMap(\.textContent), ["a", "b"])
        XCTAssertEqual(history.first?.id, original.id)
    }

    func testRecordPasteOfHistoryItemBumpsIt() throws {
        let context = try makeContext()
        let item = makeItem("a", copiedAt: Date().addingTimeInterval(-86_400), in: context)
        let now = Date(timeIntervalSince1970: 2_000_000_000)

        ClipStore.recordPaste([item], in: context, now: now)

        XCTAssertEqual(item.copiedAt, now)
        XCTAssertEqual(try allItems(in: context).count, 1)
    }

    // MARK: - Migration

    func testDetachSharedPinboardClipsIsIdempotent() throws {
        let context = try makeContext()
        let item = makeItem("shared", in: context)
        let pinboard = makePinboard(in: context)
        let legacyEntry = PinboardEntry(clipboardItem: item, pinboard: pinboard)
        context.insert(legacyEntry)
        try context.save()

        XCTAssertEqual(ClipStore.detachSharedPinboardClips(in: context), 1)

        let pinned = try XCTUnwrap(legacyEntry.clipboardItem)
        XCTAssertNotEqual(pinned.id, item.id)
        XCTAssertFalse(pinned.isInHistory)
        XCTAssertEqual(pinned.textContent, "shared")
        XCTAssertEqual(try historyTexts(in: context), ["shared"])

        XCTAssertEqual(ClipStore.detachSharedPinboardClips(in: context), 0)
        XCTAssertEqual(try allItems(in: context).count, 2)
    }

    // MARK: - Retention

    func testPurgeHistoryDeletesOnlyExpiredHistoryItems() throws {
        let context = try makeContext()
        let now = Date()
        let old = makeItem("old", copiedAt: now.addingTimeInterval(-40 * 86_400), in: context)
        makeItem("recent", copiedAt: now.addingTimeInterval(-86_400), in: context)
        let pinboard = makePinboard(in: context)
        ClipStore.add(old, to: pinboard, in: context)

        let deleted = ClipStore.purgeHistory(olderThan: now.addingTimeInterval(-30 * 86_400), in: context)

        XCTAssertEqual(deleted, 1)
        XCTAssertEqual(try historyTexts(in: context), ["recent"])
        XCTAssertEqual(try entries(in: context).compactMap { $0.clipboardItem?.textContent }, ["old"])
    }
}

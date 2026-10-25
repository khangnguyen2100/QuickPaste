import XCTest
import SwiftData

/// Frozen copies of the v1.0.0 (e52b39e) stored models. Do not edit.
enum LegacyV1 {

    @Model
    final class ClipboardItem {
        var id: UUID
        var contentTypeRaw: String
        @Attribute(.externalStorage) var rawData: Data
        var textContent: String?
        @Attribute(.externalStorage) var thumbnailData: Data?
        var sourceAppName: String?
        var sourceAppBundleId: String?
        var contentHash: String
        var copiedAt: Date
        var userTitle: String?
        var isPinned: Bool

        init(contentTypeRaw: String, rawData: Data, textContent: String? = nil, contentHash: String) {
            self.id = UUID()
            self.contentTypeRaw = contentTypeRaw
            self.rawData = rawData
            self.textContent = textContent
            self.contentHash = contentHash
            self.copiedAt = Date()
            self.isPinned = false
        }
    }

    @Model
    final class Pinboard {
        var id: UUID
        var name: String
        var displayOrder: Int
        var createdAt: Date

        @Relationship(deleteRule: .cascade, inverse: \LegacyV1.PinboardEntry.pinboard)
        var entries: [LegacyV1.PinboardEntry]

        init(name: String, displayOrder: Int = 0) {
            self.id = UUID()
            self.name = name
            self.displayOrder = displayOrder
            self.createdAt = Date()
            self.entries = []
        }
    }

    @Model
    final class PinboardEntry {
        var id: UUID
        var displayOrder: Int
        var addedAt: Date

        var clipboardItem: LegacyV1.ClipboardItem?
        var pinboard: LegacyV1.Pinboard?

        init(clipboardItem: LegacyV1.ClipboardItem, pinboard: LegacyV1.Pinboard, displayOrder: Int = 0) {
            self.id = UUID()
            self.displayOrder = displayOrder
            self.addedAt = Date()
            self.clipboardItem = clipboardItem
            self.pinboard = pinboard
        }
    }

    @Model
    final class ExcludedApp {
        var bundleId: String
        var appName: String

        init(bundleId: String, appName: String) {
            self.bundleId = bundleId
            self.appName = appName
        }
    }

    static let schema = Schema([
        LegacyV1.ClipboardItem.self,
        LegacyV1.Pinboard.self,
        LegacyV1.PinboardEntry.self,
        LegacyV1.ExcludedApp.self,
    ])
}

@MainActor
final class LegacyMigrationTests: XCTestCase {

    func testV1StoreMigratesAndStaysOpenableByV1() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("QuickPaste.store")
        let pinnedText = "pinned in v1"

        do {
            let container = try ModelContainer(for: LegacyV1.schema, configurations: [ModelConfiguration(url: url)])
            let context = container.mainContext
            let blob = LegacyV1.ClipboardItem(
                contentTypeRaw: "plainText",
                rawData: Data(repeating: 0xAB, count: 300_000),
                textContent: "blob",
                contentHash: "blob"
            )
            let pinned = LegacyV1.ClipboardItem(
                contentTypeRaw: "plainText",
                rawData: Data(pinnedText.utf8),
                textContent: pinnedText,
                contentHash: pinnedText
            )
            pinned.isPinned = true
            let pinboard = LegacyV1.Pinboard(name: "Board")
            context.insert(blob)
            context.insert(pinned)
            context.insert(pinboard)
            context.insert(LegacyV1.PinboardEntry(clipboardItem: pinned, pinboard: pinboard))
            context.insert(LegacyV1.ExcludedApp(bundleId: "com.example.app", appName: "Example"))
            try context.save()
        }

        do {
            let container = try ModelContainer(
                for: ClipboardItem.self, Pinboard.self, PinboardEntry.self, ExcludedApp.self,
                configurations: ModelConfiguration(url: url)
            )
            let context = container.mainContext

            let items = try context.fetch(FetchDescriptor<ClipboardItem>())
            XCTAssertEqual(items.count, 2)
            XCTAssertTrue(items.allSatisfy(\.isInHistory))
            XCTAssertEqual(items.first { $0.textContent == "blob" }?.rawData.count, 300_000)
            let entries = try context.fetch(FetchDescriptor<PinboardEntry>())
            XCTAssertEqual(entries.count, 1)
            XCTAssertEqual(entries.first?.clipboardItem?.textContent, pinnedText)

            XCTAssertEqual(ClipStore.detachSharedPinboardClips(in: context), 1)
            ClipStore.purgeHistory(olderThan: Date().addingTimeInterval(86_400), in: context)

            let entry = try XCTUnwrap(context.fetch(FetchDescriptor<PinboardEntry>()).first)
            let clip = try XCTUnwrap(entry.clipboardItem)
            XCTAssertEqual(clip.textContent, pinnedText)
            XCTAssertFalse(clip.isInHistory)
            XCTAssertTrue(clip.isPinned)
            XCTAssertEqual(ClipStore.historyCount(in: context), 0)
        }

        do {
            let container = try ModelContainer(for: LegacyV1.schema, configurations: [ModelConfiguration(url: url)])
            let entries = try container.mainContext.fetch(FetchDescriptor<LegacyV1.PinboardEntry>())
            XCTAssertEqual(entries.count, 1)
            XCTAssertEqual(entries.first?.clipboardItem?.textContent, pinnedText)
            XCTAssertEqual(entries.first?.clipboardItem?.isPinned, true)
        }
    }
}

import AppKit
import SwiftData
import XCTest

final class ImageHandlingTests: XCTestCase {

    // MARK: - Thumbnails

    func testThumbnailIsDownsampledKeepingAspectRatio() throws {
        let thumbnail = try XCTUnwrap(ImageConverter.thumbnail(from: makeImageData(width: 2000, height: 1000), maxPixelSize: 640))
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: thumbnail))
        XCTAssertEqual(bitmap.pixelsWide, 640)
        XCTAssertEqual(bitmap.pixelsHigh, 320)
    }

    func testSmallImagesAreNotEnlarged() throws {
        let thumbnail = try XCTUnwrap(ImageConverter.thumbnail(from: makeImageData(width: 20, height: 10, type: .tiff)))
        XCTAssertEqual(NSBitmapImageRep(data: thumbnail)?.pixelsWide, 20)
    }

    func testInvalidImageData() {
        XCTAssertNil(ImageConverter.thumbnail(from: Data("nope".utf8)))
        XCTAssertNil(ImageConverter.pngAndTIFF(from: Data("nope".utf8)))
    }

    // MARK: - Temporary files

    /// Regression: files were never cleaned up, so every pasted image stayed on disk.
    func testOldFilesAreRemovedAndRecentOnesKept() throws {
        let store = TemporaryImageStore(directory: try makeTemporaryDirectory())
        let old = try XCTUnwrap(store.write(Data([1]), sourceApp: "App"))
        let recent = try XCTUnwrap(store.write(Data([2]), sourceApp: "App"))
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -7200)], ofItemAtPath: old.path)

        store.removeFiles(olderThan: Date(timeIntervalSinceNow: -3600))

        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: recent.path))
    }

    /// Regression: dragging two images copied in the same second gave the first file the second one's contents.
    func testSameSecondImagesGetDifferentNames() {
        let date = Date()
        XCTAssertNotEqual(
            TemporaryImageStore.filename(sourceApp: "App", date: date),
            TemporaryImageStore.filename(sourceApp: "App", date: date)
        )
    }

    func testFilenameCannotEscapeDirectory() {
        let name = TemporaryImageStore.filename(sourceApp: "../../etc/Évil", date: Date())
        XCTAssertFalse(name.contains("/"))
        XCTAssertFalse(name.contains(".."))
        XCTAssertTrue(TemporaryImageStore.filename(sourceApp: "微信", date: Date()).hasPrefix("QuickPaste "))
    }
}

@MainActor
final class ClipCaptureTests: XCTestCase {

    private func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: ClipboardItem.self, Pinboard.self, PinboardEntry.self, ExcludedApp.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    private func capture(_ text: String, at date: Date) -> ClipCapture {
        ClipCapture(
            content: .init(contentType: .plainText, rawData: Data(text.utf8), textContent: text),
            sourceAppName: "Notes", sourceAppBundleId: "com.apple.Notes", capturedAt: date
        )
    }

    func testHashIsSHA256() {
        XCTAssertEqual(
            capture("abc", at: Date()).contentHash,
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }

    func testOnlyImagesGetThumbnails() {
        XCTAssertNil(capture("abc", at: Date()).thumbnailData)
        let image = ClipCapture(content: .init(contentType: .image, rawData: makeImageData(width: 8, height: 8), textContent: nil))
        XCTAssertNotNil(image.thumbnailData)
    }

    func testInsertStoresCapture() throws {
        let container = try makeContainer()
        let date = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(ClipStore.insert(capture("abc", at: date), in: container.mainContext))

        let item = try XCTUnwrap(try container.mainContext.fetch(FetchDescriptor<ClipboardItem>()).first)
        XCTAssertEqual(item.textContent, "abc")
        XCTAssertEqual(item.sourceAppBundleId, "com.apple.Notes")
        XCTAssertEqual(item.copiedAt, date)
    }

    func testRepeatedCopyIsOnlySkippedWithinWindow() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let date = Date()
        XCTAssertTrue(ClipStore.insert(capture("abc", at: date), in: context))
        XCTAssertFalse(ClipStore.insert(capture("abc", at: date.addingTimeInterval(5)), in: context))
        XCTAssertTrue(ClipStore.insert(capture("other", at: date.addingTimeInterval(5)), in: context))
        XCTAssertTrue(ClipStore.insert(capture("abc", at: date.addingTimeInterval(11)), in: context))
        XCTAssertEqual(ClipStore.historyCount(in: context), 3)
    }

    func testDataLoaderReadsThroughSeparateContext() async throws {
        let container = try makeContainer()
        ClipStore.insert(capture("abc", at: Date()), in: container.mainContext)
        let item = try XCTUnwrap(try container.mainContext.fetch(FetchDescriptor<ClipboardItem>()).first)

        let data = await ClipDataLoader.data(for: item)
        let count = await ClipDataLoader.byteCount(for: item)

        XCTAssertEqual(data, Data("abc".utf8))
        XCTAssertEqual(count, 3)
    }

    /// Regression: the order was the pinboard count, which collides after deleting an earlier pinboard.
    func testNewPinboardGoesLastAfterADeletion() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let first = ClipStore.createPinboard(named: "A", in: context)
        ClipStore.createPinboard(named: "B", in: context)
        let last = ClipStore.createPinboard(named: "C", in: context)
        ClipStore.deletePinboard(first, in: context)
        XCTAssertGreaterThan(ClipStore.createPinboard(named: "D", in: context).displayOrder, last.displayOrder)
    }
}

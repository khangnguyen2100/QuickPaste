import AppKit
import SwiftData
import UniformTypeIdentifiers
import XCTest

@MainActor
final class PasteServiceTests: XCTestCase {

    private let service = PasteService()

    private func item(_ type: ContentType, _ text: String?, raw: Data? = nil) -> ClipboardItem {
        ClipboardItem(contentType: type, rawData: raw ?? Data((text ?? "").utf8), textContent: text, contentHash: "h")
    }

    private func fileItem(_ path: String) -> ClipboardItem {
        let url = URL(fileURLWithPath: path)
        return item(.fileURL, url.lastPathComponent, raw: Data(url.absoluteString.utf8))
    }

    func testPlainText() {
        let pasteboard = makePasteboard()
        service.write([item(.plainText, "hello")], to: pasteboard)
        XCTAssertEqual(pasteboard.string(forType: .string), "hello")
    }

    func testHTMLKeepsFormattingAndPlainText() {
        let pasteboard = makePasteboard()
        service.write([item(.html, "hi", raw: Data("<b>hi</b>".utf8))], to: pasteboard)
        XCTAssertEqual(pasteboard.string(forType: .string), "hi")
        XCTAssertEqual(pasteboard.string(forType: .html), "<b>hi</b>")
    }

    func testLinkWithTrailingNewline() {
        let pasteboard = makePasteboard()
        service.write([item(.url, "https://example.com/\n")], to: pasteboard)
        XCTAssertEqual(pasteboard.string(forType: .URL), "https://example.com/")
    }

    func testSeveralTextsAreJoined() {
        let pasteboard = makePasteboard()
        service.write([item(.plainText, "one"), item(.plainText, "two")], to: pasteboard)
        XCTAssertEqual(pasteboard.string(forType: .string), "one\ntwo")
    }

    func testSeveralFilesKeepOrder() {
        let pasteboard = makePasteboard()
        service.write([fileItem("/tmp/b c.txt"), fileItem("/tmp/a.txt")], to: pasteboard)
        let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL]
        XCTAssertEqual(urls?.map(\.path), ["/tmp/b c.txt", "/tmp/a.txt"])
    }

    func testImageIsWrittenAsFileAndPNG() throws {
        let pasteboard = makePasteboard()
        service.write([item(.image, nil, raw: makeImageData(width: 4, height: 4, type: .tiff))], to: pasteboard)
        XCTAssertNotNil(pasteboard.data(forType: .png))
        let url = try XCTUnwrap((pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL])?.first)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        try? FileManager.default.removeItem(at: url)
    }

    func testNothingToWriteLeavesPasteboardAlone() {
        let pasteboard = makePasteboard()
        pasteboard.setString("mine", forType: .string)
        service.write([], to: pasteboard)
        XCTAssertEqual(pasteboard.string(forType: .string), "mine")
    }

    // MARK: - Dragging

    /// Regression: dragging a file clip used its display name as the URL, so the file never arrived.
    func testFileClipResolvesToRealFile() {
        XCTAssertEqual(fileItem("/tmp/My Notes.txt").fileURL?.path, "/tmp/My Notes.txt")
        XCTAssertNil(item(.plainText, "file:///tmp/a").fileURL)
    }

    func testDragCarriesClipID() {
        let provider = item(.plainText, "x").dragProvider()
        XCTAssertTrue(provider.registeredTypeIdentifiers.contains(UTType.quickPasteClipboardItemID.identifier))
    }
}

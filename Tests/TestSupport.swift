import AppKit
import SwiftData
import XCTest

/// A solid-color image in the given format.
func makeImageData(width: Int, height: Int, type: NSBitmapImageRep.FileType = .png) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    return bitmap.representation(using: type, properties: [:])!
}

extension XCTestCase {
    /// An empty directory that is deleted when the test ends.
    func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("QuickPasteTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    /// A private pasteboard, so tests never touch the user's clipboard.
    @MainActor
    func makePasteboard() -> NSPasteboard {
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.clearContents()
        addTeardownBlock { @MainActor in pasteboard.releaseGlobally() }
        return pasteboard
    }
}

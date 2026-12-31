import AppKit
import UniformTypeIdentifiers

extension UTType {
    /// Carries a clip's id when it is dragged onto a pinboard. Declared in Info.plist.
    static let quickPasteClipboardItemID = UTType(exportedAs: "com.khangng2100.QuickPaste.clipboard-item-id")
}

extension ClipboardItem {
    /// The URL a file clip points at. `textContent` holds only the file's display name.
    var fileURL: URL? {
        guard contentType == .fileURL else { return nil }
        return String(data: rawData, encoding: .utf8).flatMap(URL.init(string:))
    }

    /// The URL a link clip points at. Copied links often carry a trailing line break.
    var linkURL: URL? {
        textContent.flatMap { URL(string: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    func dragProvider() -> NSItemProvider {
        let provider = contentProvider()
        provider.registerDataRepresentation(
            forTypeIdentifier: UTType.quickPasteClipboardItemID.identifier,
            visibility: .ownProcess
        ) { [id] completion in
            completion(Data(id.uuidString.utf8), nil)
            return nil
        }
        return provider
    }

    private func contentProvider() -> NSItemProvider {
        let text = NSItemProvider(object: (textContent ?? "") as NSString)

        switch contentType {
        case .plainText, .richText, .html, .color, .unknown:
            return text
        case .url:
            return linkURL.map { NSItemProvider(object: $0 as NSURL) } ?? text
        case .fileURL:
            return fileURL.map { NSItemProvider(object: $0 as NSURL) } ?? text
        case .image:
            guard let png = ImageConverter.pngAndTIFF(from: rawData)?.png,
                  let url = TemporaryImageStore.shared.write(png, sourceApp: sourceAppName, date: copiedAt) else {
                return NSItemProvider()
            }
            return NSItemProvider(contentsOf: url) ?? NSItemProvider()
        }
    }
}

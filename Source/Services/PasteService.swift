import AppKit

@MainActor
struct PasteService {

    private static let tempDir = NSTemporaryDirectory() + "QuickPaste/"

    func paste(item: ClipboardItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()

        switch item.contentType {
        case .plainText, .html, .richText:
            if let text = item.textContent {
                pasteboard.setString(text, forType: .string)
            }
            // Also set original format for rich text / HTML
            if item.contentType == .richText {
                pasteboard.setData(item.rawData, forType: .rtf)
            } else if item.contentType == .html {
                pasteboard.setData(item.rawData, forType: .html)
            }

        case .image:
            guard let prepared = Self.prepareImagePNG(item) else {
                pasteboard.setData(item.rawData, forType: .tiff)
                break
            }

            // Write the file URL first via NSURL writeObjects, then add PNG/TIFF
            // — this order is required for Ghostty to recognize it as an image file
            if let tempURL = prepared.tempURL {
                pasteboard.writeObjects([tempURL as NSURL])
            }
            pasteboard.setData(prepared.pngData, forType: .png)
            pasteboard.setData(prepared.tiffData, forType: .tiff)

        case .url:
            if let text = item.textContent {
                pasteboard.setString(text, forType: .string)
                if let url = URL(string: text) {
                    pasteboard.setString(url.absoluteString, forType: .URL)
                }
            }

        case .fileURL:
            if let text = item.textContent,
               let urlString = String(data: item.rawData, encoding: .utf8) {
                pasteboard.setString(urlString, forType: .fileURL)
                pasteboard.setString(text, forType: .string)
            }

        case .color:
            if let text = item.textContent {
                pasteboard.setString(text, forType: .string)
            }

        case .unknown:
            pasteboard.setData(item.rawData, forType: .string)
        }
    }

    func pastePlainText(item: ClipboardItem) {
        guard let text = item.textContent else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// Pastes multiple items. Images/files become multiple pasteboard file URLs (LTR order).
    func pasteItems(_ items: [ClipboardItem]) {
        switch MultiPastePlanner.plan(contentTypes: items.map(\.contentType)) {
        case .single:
            if let first = items.first { paste(item: first) }
        case .combinedText:
            pasteCombinedText(items)
        case .fileURLs:
            pasteAsFileURLs(items)
        }
    }

    func pasteCombinedText(_ items: [ClipboardItem]) {
        let combined = items
            .compactMap { $0.textContent }
            .joined(separator: "\n")
        guard !combined.isEmpty else {
            if let first = items.first { paste(item: first) }
            return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(combined, forType: .string)
    }

    private func pasteAsFileURLs(_ items: [ClipboardItem]) {
        var urls: [NSURL] = []
        for item in items {
            switch item.contentType {
            case .image:
                if let prepared = Self.prepareImagePNG(item), let tempURL = prepared.tempURL {
                    urls.append(tempURL as NSURL)
                }
            case .fileURL:
                if let urlString = String(data: item.rawData, encoding: .utf8),
                   let url = URL(string: urlString) {
                    urls.append(url as NSURL)
                }
            default:
                break
            }
        }

        guard !urls.isEmpty else {
            if let first = items.first { paste(item: first) }
            return
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(urls)
    }

    @discardableResult
    func ensureAccessibilityPermission() -> Bool {
        if AXIsProcessTrusted() { return true }
        // The kAXTrustedCheckOptionPrompt constant is treated as non-Sendable under Swift 6
        // strict concurrency, so use the same string value directly.
        let promptKey = "AXTrustedCheckOptionPrompt" as CFString
        return AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
    }

    func simulatePasteKeystroke() {
        guard AXIsProcessTrusted() else { return }
        let source = CGEventSource(stateID: .combinedSessionState)
        let vKey: CGKeyCode = 0x09 // kVK_ANSI_V
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true)
        keyDown?.flags = .maskCommand
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false)
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    func cleanupTempFiles() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: Self.tempDir) else { return }
        let cutoff = Date().addingTimeInterval(-3600)
        for file in files {
            let path = Self.tempDir + file
            guard let attrs = try? fm.attributesOfItem(atPath: path),
                  let modified = attrs[.modificationDate] as? Date,
                  modified < cutoff else { continue }
            try? fm.removeItem(atPath: path)
        }
    }

    private static let filenameDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return f
    }()

    private struct PreparedImagePNG {
        let pngData: Data
        let tiffData: Data
        let tempURL: URL?
    }

    private static func prepareImagePNG(_ item: ClipboardItem) -> PreparedImagePNG? {
        guard let image = NSImage(data: item.rawData),
              let tiffData = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let pngData = bitmap.representation(using: .png, properties: [:]) else {
            return nil
        }
        let tempURL = writeTempPNG(pngData, sourceApp: item.sourceAppName)
        return PreparedImagePNG(pngData: pngData, tiffData: tiffData, tempURL: tempURL)
    }

    private static func writeTempPNG(_ data: Data, sourceApp: String?) -> URL? {
        try? FileManager.default.createDirectory(atPath: tempDir, withIntermediateDirectories: true)
        let asciiOnly = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 -_")
        let safeName = sourceApp?
            .unicodeScalars.filter { asciiOnly.contains($0) }
            .reduce(into: "") { $0.append(String($1)) }
            .trimmingCharacters(in: .whitespaces)
        let appName = (safeName?.isEmpty ?? true) ? "QuickPaste" : safeName!
        let timestamp = filenameDateFormatter.string(from: Date())
        let unique = UUID().uuidString.prefix(8)
        let filename = "\(appName) \(timestamp) \(unique).png" as String
        let url = URL(fileURLWithPath: tempDir + filename)
        do {
            try data.write(to: url)
            return url
        } catch {
            return nil
        }
    }
}

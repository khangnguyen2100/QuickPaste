import AppKit

/// Writes clips to the pasteboard and sends ⌘V to the frontmost app.
/// Call `ClipboardMonitor.skipNextChange()` before any method that writes.
@MainActor
struct PasteService {

    /// Several items are written together: images and files as file URLs (left to right), anything else as joined text.
    func write(_ items: [ClipboardItem], to pasteboard: NSPasteboard = .general) {
        guard let first = items.first else { return }
        switch MultiPastePlanner.plan(contentTypes: items.map(\.contentType)) {
        case .single:
            write(first, to: pasteboard)
        case .combinedText:
            let combined = items.compactMap(\.textContent).joined(separator: "\n")
            guard !combined.isEmpty else { return write(first, to: pasteboard) }
            pasteboard.clearContents()
            pasteboard.setString(combined, forType: .string)
        case .fileURLs:
            let urls = items.compactMap { item in
                item.contentType == .image ? Self.exportImage(item)?.url : item.fileURL
            }
            guard !urls.isEmpty else { return write(first, to: pasteboard) }
            pasteboard.clearContents()
            pasteboard.writeObjects(urls as [NSURL])
        }
    }

    private func write(_ item: ClipboardItem, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()

        switch item.contentType {
        case .plainText, .color:
            setString(item.textContent, on: pasteboard)

        case .richText:
            setString(item.textContent, on: pasteboard)
            pasteboard.setData(item.rawData, forType: .rtf)

        case .html:
            setString(item.textContent, on: pasteboard)
            pasteboard.setData(item.rawData, forType: .html)

        case .image:
            guard let image = Self.exportImage(item) else {
                pasteboard.setData(item.rawData, forType: .tiff)
                return
            }
            // The file URL must come before PNG/TIFF for Ghostty to recognize an image file.
            if let url = image.url {
                pasteboard.writeObjects([url as NSURL])
            }
            pasteboard.setData(image.png, forType: .png)
            pasteboard.setData(image.tiff, forType: .tiff)

        case .url:
            setString(item.textContent, on: pasteboard)
            if let url = item.linkURL {
                pasteboard.setString(url.absoluteString, forType: .URL)
            }

        case .fileURL:
            if let url = item.fileURL {
                pasteboard.setString(url.absoluteString, forType: .fileURL)
            }
            setString(item.textContent, on: pasteboard)

        case .unknown:
            pasteboard.setData(item.rawData, forType: .string)
        }
    }

    private func setString(_ text: String?, on pasteboard: NSPasteboard) {
        guard let text else { return }
        pasteboard.setString(text, forType: .string)
    }

    private static func exportImage(_ item: ClipboardItem) -> (png: Data, tiff: Data, url: URL?)? {
        guard let image = ImageConverter.pngAndTIFF(from: item.rawData) else { return nil }
        let url = TemporaryImageStore.shared.write(image.png, sourceApp: item.sourceAppName)
        return (image.png, image.tiff, url)
    }

    // MARK: - Accessibility

    /// Sending ⌘V to other apps needs Accessibility access; shows the system prompt if it's missing.
    func requestAccessibilityPermission() {
        guard !AXIsProcessTrusted() else { return }
        // kAXTrustedCheckOptionPrompt isn't Sendable under Swift 6 strict concurrency, so use its value directly.
        let promptKey = "AXTrustedCheckOptionPrompt" as CFString
        _ = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
    }

    func simulatePasteKeystroke() {
        guard AXIsProcessTrusted() else { return }
        let source = CGEventSource(stateID: .combinedSessionState)
        let vKey: CGKeyCode = 0x09 // kVK_ANSI_V
        for keyDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: keyDown)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }
}

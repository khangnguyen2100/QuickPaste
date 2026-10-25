import SwiftUI
import AppKit

struct SelectableTextView: NSViewRepresentable {
    let text: String
    var isMonospaced: Bool = false
    var fontSize: CGFloat = 14
    var lineSpacing: CGFloat = 5
    var contentInsets: NSEdgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)

    final class Coordinator {
        var appliedContent: AppliedContent?
    }

    struct AppliedContent: Equatable {
        let text: String
        let isMonospaced: Bool
        let fontSize: CGFloat
        let lineSpacing: CGFloat
        let colorScheme: ColorScheme
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.scrollerStyle = .overlay

        let contentSize = scrollView.contentSize
        let textContainer = NSTextContainer(
            size: NSSize(width: contentSize.width, height: .greatestFiniteMagnitude)
        )
        textContainer.widthTracksTextView = true
        textContainer.heightTracksTextView = false
        textContainer.lineFragmentPadding = 0

        let layoutManager = NSLayoutManager()
        layoutManager.allowsNonContiguousLayout = true
        layoutManager.addTextContainer(textContainer)

        let textStorage = NSTextStorage()
        textStorage.addLayoutManager(layoutManager)

        let textView = NSTextView(frame: .zero, textContainer: textContainer)
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.isRichText = false
        textView.allowsUndo = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 0, height: 0)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.usesFindBar = false
        textView.usesFontPanel = false
        textView.smartInsertDeleteEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false

        scrollView.documentView = textView
        scrollView.contentInsets = contentInsets

        applyText(to: textView, context: context)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        scrollView.contentInsets = contentInsets
        applyText(to: textView, context: context)
    }

    private func applyText(to textView: NSTextView, context: Context) {
        let content = AppliedContent(
            text: text,
            isMonospaced: isMonospaced,
            fontSize: fontSize,
            lineSpacing: lineSpacing,
            colorScheme: context.environment.colorScheme
        )
        let previous = context.coordinator.appliedContent
        guard previous != content else { return }
        context.coordinator.appliedContent = content

        let font: NSFont = isMonospaced
            ? NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
            : NSFont.systemFont(ofSize: fontSize)

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing

        let textColor: NSColor = content.colorScheme == .dark
            ? NSColor(white: 0.92, alpha: 1.0)
            : NSColor(white: 0.18, alpha: 1.0)

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor,
            .paragraphStyle: paragraph
        ]

        let attributed = NSAttributedString(string: displayText, attributes: attributes)
        textView.textStorage?.setAttributedString(attributed)

        if previous?.text != text {
            textView.scrollToBeginningOfDocument(nil)
        }
    }

    private static let displayLimit = 200_000

    private var displayText: String {
        let length = text.utf16.count
        guard length > Self.displayLimit else { return text }
        let shown = String(text.unicodeScalars.prefix(Self.displayLimit))
        return shown + "\n\n… Showing the first \(shown.utf16.count.formatted()) of \(length.formatted()) characters. Paste uses the full text."
    }
}

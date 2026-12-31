import SwiftUI

enum TextHighlighter {
    static func highlight(
        _ text: String,
        query: String,
        backgroundColor: Color = .accentColor.opacity(0.3)
    ) -> AttributedString {
        var attributed = AttributedString(text)
        for range in matches(of: query, in: text) {
            guard let start = AttributedString.Index(range.lowerBound, within: attributed),
                  let end = AttributedString.Index(range.upperBound, within: attributed) else { continue }
            attributed[start..<end].backgroundColor = backgroundColor
        }
        return attributed
    }

    /// Searches `text` itself rather than a lowercased copy: lowercasing can change the length ("İ" becomes two
    /// characters), so positions found in the copy may point at the wrong place in the original.
    static func matches(of query: String, in text: String) -> [Range<String.Index>] {
        guard !query.isEmpty else { return [] }
        var ranges: [Range<String.Index>] = []
        var searchStart = text.startIndex
        while searchStart < text.endIndex,
              let range = text.range(of: query, options: .caseInsensitive, range: searchStart..<text.endIndex, locale: .current),
              !range.isEmpty {
            ranges.append(range)
            searchStart = range.upperBound
        }
        return ranges
    }
}

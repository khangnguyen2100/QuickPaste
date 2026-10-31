import Foundation

enum MultiPastePlan: Equatable {
    case single
    case combinedText
    case fileURLs
}

enum MultiPastePlanner {
    /// Left-to-right visual order for the horizontal card stack (index 0 = leftmost).
    static func orderedIndices(_ selected: Set<Int>) -> [Int] {
        selected.sorted()
    }

    static func plan(contentTypes: [ContentType]) -> MultiPastePlan {
        guard contentTypes.count > 1 else { return .single }
        if contentTypes.allSatisfy({ $0 == .image || $0 == .fileURL }) {
            return .fileURLs
        }
        return .combinedText
    }
}

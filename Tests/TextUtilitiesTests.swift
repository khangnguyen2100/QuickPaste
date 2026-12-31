import XCTest

final class TextUtilitiesTests: XCTestCase {

    private func matches(_ query: String, in text: String) -> [String] {
        TextHighlighter.matches(of: query, in: text).map { String(text[$0]) }
    }

    func testMatchesIgnoreCase() {
        XCTAssertEqual(matches("ab", in: "ABcabAb"), ["AB", "ab", "Ab"])
    }

    func testNoMatches() {
        XCTAssertEqual(matches("", in: "abc"), [])
        XCTAssertEqual(matches("x", in: "abc"), [])
        XCTAssertEqual(matches("x", in: ""), [])
    }

    /// Regression: positions came from a lowercased copy, which is longer than the original for characters like "İ".
    func testMatchesStayAlignedAfterCharactersThatGrowWhenLowercased() {
        XCTAssertEqual(matches("stan", in: "İİİ İstanbul"), ["stan"])
        XCTAssertEqual(matches("cat", in: "🇻🇳 Cat"), ["Cat"])
    }

    func testByteCounts() {
        XCTAssertEqual(ByteCountFormat.string(2048), "2 KB")
        XCTAssertEqual(ByteCountFormat.string(1_572_864), "1.5 MB")
    }
}

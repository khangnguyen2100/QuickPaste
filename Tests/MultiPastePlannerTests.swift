import XCTest

final class MultiPastePlannerTests: XCTestCase {

    func testOrderedIndices_leftToRightAscending() {
        XCTAssertEqual(MultiPastePlanner.orderedIndices([2, 0, 1]), [0, 1, 2])
    }

    func testPlan_singleItem() {
        XCTAssertEqual(MultiPastePlanner.plan(contentTypes: [.image]), .single)
    }

    func testPlan_multipleImages_usesFileURLs() {
        XCTAssertEqual(
            MultiPastePlanner.plan(contentTypes: [.image, .image, .image]),
            .fileURLs
        )
    }

    func testPlan_imagesAndFiles_usesFileURLs() {
        XCTAssertEqual(
            MultiPastePlanner.plan(contentTypes: [.image, .fileURL]),
            .fileURLs
        )
    }

    func testPlan_multipleText_usesCombinedText() {
        XCTAssertEqual(
            MultiPastePlanner.plan(contentTypes: [.plainText, .plainText]),
            .combinedText
        )
    }

    func testPlan_mixedTextAndImage_usesCombinedText() {
        XCTAssertEqual(
            MultiPastePlanner.plan(contentTypes: [.plainText, .image]),
            .combinedText
        )
    }
}

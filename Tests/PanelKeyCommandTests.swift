import AppKit
import XCTest

final class PanelKeyCommandTests: XCTestCase {

    func testArrowsMoveSelection() {
        XCTAssertEqual(PanelKeyCommand(keyCode: 123, modifiers: []), .moveSelection(by: -1, extend: false))
        XCTAssertEqual(PanelKeyCommand(keyCode: 124, modifiers: .shift), .moveSelection(by: 1, extend: true))
    }

    func testCommandArrowsSwitchTabs() {
        XCTAssertEqual(PanelKeyCommand(keyCode: 123, modifiers: .command), .switchTab(by: -1))
        XCTAssertEqual(PanelKeyCommand(keyCode: 124, modifiers: .command), .switchTab(by: 1))
    }

    func testOtherKeys() {
        XCTAssertEqual(PanelKeyCommand(keyCode: 36, modifiers: []), .paste)
        XCTAssertEqual(PanelKeyCommand(keyCode: 49, modifiers: []), .toggleQuickLook)
        XCTAssertEqual(PanelKeyCommand(keyCode: 51, modifiers: []), .deleteSelection)
        XCTAssertEqual(PanelKeyCommand(keyCode: 117, modifiers: []), .deleteSelection)
        XCTAssertEqual(PanelKeyCommand(keyCode: 53, modifiers: []), .dismiss)
        XCTAssertNil(PanelKeyCommand(keyCode: 0, modifiers: []))
    }

    /// Deleting text in the search field must never delete clips.
    func testDeleteAndSpaceStayWithTheSearchField() {
        XCTAssertFalse(PanelKeyCommand.deleteSelection.worksWhileEditingText)
        XCTAssertFalse(PanelKeyCommand.toggleQuickLook.worksWhileEditingText)
        XCTAssertTrue(PanelKeyCommand.paste.worksWhileEditingText)
        XCTAssertTrue(PanelKeyCommand.dismiss.worksWhileEditingText)
    }

    func testTypingStartsSearch() {
        for character in ["a", "Z", "7", "/", "é", "+"] {
            XCTAssertTrue(PanelKeyCommand.startsSearch(charactersIgnoringModifiers: character, modifiers: []), character)
        }
        XCTAssertTrue(PanelKeyCommand.startsSearch(charactersIgnoringModifiers: "A", modifiers: .shift))
    }

    func testShortcutsAndControlKeysDoNotStartSearch() {
        XCTAssertFalse(PanelKeyCommand.startsSearch(charactersIgnoringModifiers: "a", modifiers: .command))
        XCTAssertFalse(PanelKeyCommand.startsSearch(charactersIgnoringModifiers: "a", modifiers: .control))
        for character in [" ", "\r", "\u{1b}", "\u{7f}", "\u{F702}"] {
            XCTAssertFalse(PanelKeyCommand.startsSearch(charactersIgnoringModifiers: character, modifiers: []))
        }
        XCTAssertFalse(PanelKeyCommand.startsSearch(charactersIgnoringModifiers: nil, modifiers: []))
    }
}

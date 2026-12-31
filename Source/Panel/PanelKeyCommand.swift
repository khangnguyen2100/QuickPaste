import AppKit

/// What a key press means while the panel is open.
enum PanelKeyCommand: Equatable {
    case switchTab(by: Int)
    case moveSelection(by: Int, extend: Bool)
    case deleteSelection
    case toggleQuickLook
    case paste
    case dismiss

    private enum KeyCode {
        static let returnKey: UInt16 = 36
        static let space: UInt16 = 49
        static let delete: UInt16 = 51
        static let escape: UInt16 = 53
        static let forwardDelete: UInt16 = 117
        static let leftArrow: UInt16 = 123
        static let rightArrow: UInt16 = 124
    }

    init?(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        switch keyCode {
        case KeyCode.leftArrow, KeyCode.rightArrow:
            let offset = keyCode == KeyCode.rightArrow ? 1 : -1
            self = modifiers.contains(.command)
                ? .switchTab(by: offset)
                : .moveSelection(by: offset, extend: modifiers.contains(.shift))
        case KeyCode.delete, KeyCode.forwardDelete: self = .deleteSelection
        case KeyCode.space: self = .toggleQuickLook
        case KeyCode.returnKey: self = .paste
        case KeyCode.escape: self = .dismiss
        default: return nil
        }
    }

    /// Commands that still apply while the search field is being edited; other keys go to the text field.
    var worksWhileEditingText: Bool {
        switch self {
        case .switchTab, .moveSelection, .paste, .dismiss: true
        case .deleteSelection, .toggleQuickLook: false
        }
    }

    /// Whether typing this should start a search (excludes Space, control characters and modifier combos).
    static func startsSearch(charactersIgnoringModifiers: String?, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard modifiers.isDisjoint(with: [.command, .control, .option]),
              let scalars = charactersIgnoringModifiers?.unicodeScalars,
              scalars.count == 1,
              let scalar = scalars.first else {
            return false
        }
        return searchStarters.contains(scalar)
    }

    private static let searchStarters = CharacterSet.alphanumerics
        .union(.punctuationCharacters)
        .union(.symbols)
}

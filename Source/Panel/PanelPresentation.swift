/// Tracks whether the panel is showing, and decides what the shortcut should do.
struct PanelPresentation {

    enum Phase: Equatable {
        case hidden
        case visible
        case hiding
    }

    enum ToggleAction: Equatable {
        case show
        case hide
    }

    private(set) var phase: Phase = .hidden
    private var hideToken = 0

    var isVisible: Bool { phase == .visible }

    /// Hides only a panel the user can actually see; one left on another Space or screen is brought over instead.
    static func toggleAction(isVisible: Bool, isOnActiveSpace: Bool, isOnTargetScreen: Bool) -> ToggleAction {
        isVisible && isOnActiveSpace && isOnTargetScreen ? .hide : .show
    }

    mutating func show() {
        phase = .visible
        hideToken += 1
    }

    /// Returns a token to pass to `finishHide(_:)`, or nil if the panel isn't visible.
    mutating func beginHide() -> Int? {
        guard phase == .visible else { return nil }
        phase = .hiding
        hideToken += 1
        return hideToken
    }

    /// Returns false when the panel was shown again after this hide began, so it must stay on screen.
    mutating func finishHide(_ token: Int) -> Bool {
        guard phase == .hiding, token == hideToken else { return false }
        phase = .hidden
        return true
    }
}

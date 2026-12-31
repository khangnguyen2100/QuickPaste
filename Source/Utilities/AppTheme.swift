import AppKit

enum AppTheme: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    static let defaultsKey = "appTheme"

    var id: String { rawValue }

    static func current(in defaults: UserDefaults = .standard) -> AppTheme {
        defaults.string(forKey: defaultsKey).flatMap(AppTheme.init(rawValue:)) ?? .system
    }

    @MainActor
    func apply() {
        NSApp.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

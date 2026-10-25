import Foundation

enum HistoryRetention: String, CaseIterable, Identifiable, Sendable {
    case oneWeek
    case oneMonth
    case twoMonths
    case threeMonths
    case sixMonths
    case oneYear
    case forever

    static let defaultsKey = "historyRetention"
    static let defaultValue: HistoryRetention = .threeMonths
    private static let legacyLimitKey = "historyLimit"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .oneWeek: "1 Week"
        case .oneMonth: "1 Month"
        case .twoMonths: "2 Months"
        case .threeMonths: "3 Months"
        case .sixMonths: "6 Months"
        case .oneYear: "1 Year"
        case .forever: "Forever"
        }
    }

    func cutoff(from now: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .oneWeek: calendar.date(byAdding: .day, value: -7, to: now)
        case .oneMonth: calendar.date(byAdding: .month, value: -1, to: now)
        case .twoMonths: calendar.date(byAdding: .month, value: -2, to: now)
        case .threeMonths: calendar.date(byAdding: .month, value: -3, to: now)
        case .sixMonths: calendar.date(byAdding: .month, value: -6, to: now)
        case .oneYear: calendar.date(byAdding: .year, value: -1, to: now)
        case .forever: nil
        }
    }

    static func current(in defaults: UserDefaults = .standard) -> HistoryRetention {
        if let raw = defaults.string(forKey: defaultsKey), let stored = HistoryRetention(rawValue: raw) {
            return stored
        }
        // "Unlimited" under the old count-based limit was stored as 0.
        if let legacyLimit = defaults.object(forKey: legacyLimitKey) as? Int, legacyLimit == 0 {
            return .forever
        }
        return defaultValue
    }
}

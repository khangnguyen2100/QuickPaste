import XCTest

final class HistoryRetentionTests: XCTestCase {

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }

    private func makeDefaults() -> UserDefaults {
        let suite = "HistoryRetentionTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    func testCutoffUsesCalendarUnits() {
        let now = date("2026-03-31T12:00:00Z")
        XCTAssertEqual(HistoryRetention.oneWeek.cutoff(from: now, calendar: calendar), date("2026-03-24T12:00:00Z"))
        XCTAssertEqual(HistoryRetention.oneMonth.cutoff(from: now, calendar: calendar), date("2026-02-28T12:00:00Z"))
        XCTAssertEqual(HistoryRetention.threeMonths.cutoff(from: now, calendar: calendar), date("2025-12-31T12:00:00Z"))
        XCTAssertEqual(HistoryRetention.oneYear.cutoff(from: now, calendar: calendar), date("2025-03-31T12:00:00Z"))
    }

    func testForeverHasNoCutoff() {
        XCTAssertNil(HistoryRetention.forever.cutoff(from: Date(), calendar: calendar))
    }

    func testCurrentReadsStoredValue() {
        let defaults = makeDefaults()
        defaults.set(HistoryRetention.sixMonths.rawValue, forKey: HistoryRetention.defaultsKey)
        XCTAssertEqual(HistoryRetention.current(in: defaults), .sixMonths)
    }

    func testCurrentMapsLegacyUnlimitedToForever() {
        let defaults = makeDefaults()
        defaults.set(0, forKey: "historyLimit")
        XCTAssertEqual(HistoryRetention.current(in: defaults), .forever)
    }

    func testCurrentFallsBackToDefaultForLegacyCountLimit() {
        let defaults = makeDefaults()
        defaults.set(500, forKey: "historyLimit")
        XCTAssertEqual(HistoryRetention.current(in: defaults), .threeMonths)
    }

    func testCurrentDefaultsToThreeMonths() {
        XCTAssertEqual(HistoryRetention.current(in: makeDefaults()), .threeMonths)
    }
}

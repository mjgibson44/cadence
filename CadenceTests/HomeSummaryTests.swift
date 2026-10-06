import XCTest
@testable import Cadence

/// The phone's Home cards and Sleep page: which nights and days they read,
/// and what those add up to.
final class HomeSummaryTests: XCTestCase {

    /// Wednesday 2 Sep 2026, at noon.
    private let today = DayRows.date(for: "2026-09-02")!.addingTimeInterval(12 * 3600)

    // MARK: - Nights

    /// Oldest first, today's last — and a morning with nothing logged keeps
    /// its place rather than closing the gap.
    func testNightsRunToTodayAndKeepTheGaps() {
        let sleep = SleepStore(persisted: false)
        sleep.setEntry(SleepEntry(dateKey: "2026-09-02", bedMinutes: -90, wakeMinutes: 420))
        sleep.setEntry(SleepEntry(dateKey: "2026-08-31", bedMinutes: 30, wakeMinutes: 450))

        let nights = HomeSummary.nights(count: 3, sleepStore: sleep, today: today)

        XCTAssertEqual(nights.map(\.key), ["2026-08-31", "2026-09-01", "2026-09-02"])
        XCTAssertEqual(nights.map(\.minutes), [420, nil, 510])
        XCTAssertEqual(nights.last?.bedMinutes, -90)
    }

    /// One end logged isn't a night yet.
    func testANightNeedsBothEnds() {
        let sleep = SleepStore(persisted: false)
        sleep.setEntry(SleepEntry(dateKey: "2026-09-02", bedMinutes: nil, wakeMinutes: 420))

        let night = HomeSummary.nights(count: 1, sleepStore: sleep, today: today)[0]

        XCTAssertEqual(night.wakeMinutes, 420)
        XCTAssertNil(night.minutes)
    }

    /// The average is over the nights that have one, not the window.
    func testAverageSkipsTheMissing() {
        XCTAssertEqual(HomeSummary.average([420, nil, 480]), 450)
        XCTAssertNil(HomeSummary.average([nil, nil]))
        // Bedtimes either side of midnight average as times, not as clocks.
        XCTAssertEqual(HomeSummary.average([-30, 30]), 0)
    }

    // MARK: - Days

    private func stats(_ key: String, _ sessions: [(String, Int)]) -> DailyStats {
        var stats = DailyStats(date: key)
        let start = DayRows.date(for: key)!.addingTimeInterval(9 * 3600)
        for (typeId, minutes) in sessions {
            stats.recordFocusSession(durationSeconds: TimeInterval(minutes * 60), standingSeconds: 0,
                                     typeId: typeId, startDate: start)
        }
        return stats
    }

    /// Each day's types come in the order the types are listed, and a day's
    /// note adds no time.
    func testDayTotalsFollowTheTypeOrder() {
        var day = stats("2026-09-02", [("focus", 60), ("move", 30), ("focus", 15)])
        day.recordNote(SessionReflection(notes: "a thought"))
        let period = TrailingRows.row(days: 2, today: today)

        let totals = HomeSummary.dayTotals(period: period, statsByDay: ["2026-09-02": day],
                                           typeOrder: ["move", "focus"], today: today)

        XCTAssertEqual(totals.count, 2)
        XCTAssertTrue(totals[0].isEmpty)
        XCTAssertEqual(totals[1].map(\.typeId), ["move", "focus"])
        XCTAssertEqual(totals[1].map(\.minutes), [30, 75])
        XCTAssertEqual(HomeSummary.trackedMinutes(totals), 105)
    }

    /// The daily average divides by the days lived, not by the window's
    /// length.
    func testDailyAverageCountsOnlyTheDaysLived() {
        let period = TrailingRows.row(days: 4, today: today)
        let byDay = ["2026-08-30": stats("2026-08-30", [("focus", 120)]),
                     "2026-09-02": stats("2026-09-02", [("focus", 120)])]
        let totals = HomeSummary.dayTotals(period: period, statsByDay: byDay,
                                           typeOrder: ["focus"], today: today)

        XCTAssertEqual(HomeSummary.dailyAverage(totals, period: period, today: today), 60)
    }
}

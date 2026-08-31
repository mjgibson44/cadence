import XCTest
@testable import Cadence

/// The "or, until…" clock target. The picker shows only an hour and a minute,
/// so the day underneath it is the app's business, not the user's.
final class UntilTimeTests: XCTestCase {

    private let cal = Calendar.current

    private func at(_ hour: Int, _ minute: Int, dayOffset: Int = 0) -> Date {
        let base = cal.date(byAdding: .day, value: dayOffset, to: Date())!
        return cal.date(bySettingHour: hour, minute: minute, second: 0, of: base)!
    }

    func testTimeLaterTodayCountsToToday() {
        let now = at(14, 41)
        let target = AppState.nextOccurrence(of: at(16, 0), after: now)
        XCTAssertEqual(target.timeIntervalSince(now), 79 * 60, accuracy: 1)
    }

    func testTimeAlreadyPassedRollsToTomorrow() {
        let now = at(14, 41)
        let target = AppState.nextOccurrence(of: at(14, 30), after: now)
        XCTAssertEqual(target.timeIntervalSince(now), (24 * 60 - 11) * 60, accuracy: 1)
    }

    /// The bug: the default is stamped with the day the app launched, so a
    /// long-running app offered a target days in the past — and Start Session
    /// sat disabled with a perfectly ordinary time showing.
    func testStaleDayIsIgnored() {
        let now = at(14, 41)
        let target = AppState.nextOccurrence(of: at(16, 0, dayOffset: -3), after: now)
        XCTAssertEqual(target.timeIntervalSince(now), 79 * 60, accuracy: 1)
    }

    func testResolvedDurationIsNeverZeroForAPickedTime() {
        let state = AppState()
        state.untilTime = Date().addingTimeInterval(-90 * 60)
        state.enterUntilTime()
        XCTAssertGreaterThan(state.resolvedDuration(), 0)
    }

    func testRefreshMovesAStaleDefaultForward() {
        let state = AppState()
        state.untilTime = Date().addingTimeInterval(-90 * 60)
        state.refreshUntilTimeIfStale()
        XCTAssertGreaterThan(state.untilTime, Date())
    }

    func testRefreshLeavesADeliberateFutureChoiceAlone() {
        let state = AppState()
        let chosen = Date().addingTimeInterval(20 * 60)
        state.untilTime = chosen
        state.refreshUntilTimeIfStale()
        XCTAssertEqual(state.untilTime, chosen)
    }
}

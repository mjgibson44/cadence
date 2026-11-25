import XCTest
@testable import Cadence

/// Your week in Settings: counted from what happened, nothing guessed.
final class WeekDigestTests: XCTestCase {

    func testTheWeekIsCountedNotGuessed() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        func key(_ offset: Int) -> String { DayRows.key(for: calendar.date(byAdding: .day, value: -offset, to: today)!) }
        func at(_ offset: Int, _ hour: Int) -> Date {
            calendar.date(bySettingHour: hour, minute: 0, second: 0,
                          of: calendar.date(byAdding: .day, value: -offset, to: today)!)!
        }
        let contexts = [
            key(1): DayContext(dateKey: key(1), dayType: .home, startedAt: at(1, 8)),
            key(2): DayContext(dateKey: key(2), dayType: .office, startedAt: at(2, 9)),
            key(3): DayContext(dateKey: key(3), dayType: .home, isUnusual: true, startedAt: at(3, 9)),
            key(20): DayContext(dateKey: key(20), dayType: .home, startedAt: at(20, 8)),
        ]
        let workout = SessionEntry(id: UUID(), category: "move", durationSeconds: 3600,
                                   startDate: at(1, 11), endDate: at(1, 12))
        let focus = SessionEntry(id: UUID(), category: "focus", durationSeconds: 7200,
                                 startDate: at(1, 8), endDate: at(1, 10),
                                 reflection: SessionReflection(notes: "Great focus after the run."))
        let days = [DailyStats(date: key(1), sessionLog: [workout, focus])]
        let digest = WeekDigest.make(days: days, contexts: contexts, focusTypeId: "focus",
                                     workoutTypeId: "move", today: Date())
        XCTAssertEqual(digest.facts.first, "Started 3 of the last 7 days: 1 home, 1 office, 1 different.")
        XCTAssertTrue(digest.facts.contains("Worked out on 1 day."))
    }
}

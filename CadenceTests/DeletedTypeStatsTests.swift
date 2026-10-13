import XCTest
@testable import Cadence

/// A deleted type's sessions drop out of everything counted or drawn, and
/// come back if the type does.
@MainActor
final class DeletedTypeStatsTests: XCTestCase {

    private func entry(_ category: String, minutes: Double, isNote: Bool = false) -> SessionEntry {
        let start = Date().addingTimeInterval(-minutes * 60)
        return SessionEntry(id: UUID(), category: category, durationSeconds: minutes * 60,
                            startDate: start, endDate: Date(), isNote: isNote)
    }

    func testSessionsOfADeletedTypeAreNotShown() {
        let types = SessionTypeStore(persisted: false)
        let day = DailyStats(date: "2026-10-13", sessionLog: [
            entry("focus", minutes: 50),
            entry("gone-type", minutes: 30),
            entry("gone-type", minutes: 0, isNote: true),
        ])
        let shown = types.shown(day)
        XCTAssertEqual(shown.sessionLog.map(\.category), ["focus", "gone-type"])
        XCTAssertTrue(shown.sessionLog[1].isNote, "a note stays, whatever it was filed under")
    }

    func testOldTypeIdsThatStillMapAreKept() {
        let types = SessionTypeStore(persisted: false)
        let day = DailyStats(date: "2026-10-13", sessionLog: [entry("active", minutes: 20)])
        XCTAssertEqual(types.shown(day).sessionLog.count, 1, "pre-redesign ids map onto today's types")
    }

    func testDeletingATypeTakesItsSessionsOutOfTheTotals() {
        let types = SessionTypeStore(persisted: false)
        let day = DailyStats(date: "2026-10-13", sessionLog: [entry("meeting", minutes: 60)])
        XCTAssertEqual(types.shown(day).sessionLog.count, 1)
        types.delete(id: "meeting")
        XCTAssertTrue(types.shown(day).sessionLog.isEmpty)
        XCTAssertEqual(day.sessionLog.count, 1, "hidden, not erased")
    }
}

import XCTest
@testable import Cadence

final class DailyStatsTests: XCTestCase {

    func testEmptyStats() {
        let stats = DailyStats.empty()
        XCTAssertEqual(stats.focusSessionsCompleted, 0)
        XCTAssertEqual(stats.breakSessionsCompleted, 0)
        XCTAssertEqual(stats.totalFocusSeconds, 0)
        XCTAssertEqual(stats.totalBreakSeconds, 0)
        XCTAssertEqual(stats.totalStandingSeconds, 0)
        XCTAssertEqual(stats.totalSessions, 0)
    }

    func testRecordFocusSession() {
        var stats = DailyStats.empty()
        stats.recordFocusSession(durationSeconds: 1500, standingSeconds: 300, typeId: "focus", startDate: Date())
        XCTAssertEqual(stats.focusSessionsCompleted, 1)
        XCTAssertEqual(stats.totalFocusSeconds, 1500)
        XCTAssertEqual(stats.totalStandingSeconds, 300)
        XCTAssertEqual(stats.totalFocusMinutes, 25)
        XCTAssertEqual(stats.totalStandingMinutes, 5)
    }

    func testRecordBreakSession() {
        var stats = DailyStats.empty()
        stats.recordBreakSession(durationSeconds: 300, typeId: "active", startDate: Date())
        XCTAssertEqual(stats.breakSessionsCompleted, 1)
        XCTAssertEqual(stats.totalBreakSeconds, 300)
        XCTAssertEqual(stats.totalBreakMinutes, 5)
    }

    func testMultipleSessions() {
        var stats = DailyStats.empty()
        stats.recordFocusSession(durationSeconds: 1500, standingSeconds: 300, typeId: "focus", startDate: Date())
        stats.recordFocusSession(durationSeconds: 3000, standingSeconds: 600, typeId: "focus", startDate: Date())
        stats.recordBreakSession(durationSeconds: 300, typeId: "stretch", startDate: Date())

        XCTAssertEqual(stats.focusSessionsCompleted, 2)
        XCTAssertEqual(stats.breakSessionsCompleted, 1)
        XCTAssertEqual(stats.totalSessions, 3)
        XCTAssertEqual(stats.totalFocusSeconds, 4500)
        XCTAssertEqual(stats.totalStandingSeconds, 900)
    }

    func testPerTypeMinutes() {
        var stats = DailyStats.empty()
        stats.recordBreakSession(durationSeconds: 600, typeId: "move", startDate: Date())
        stats.recordBreakSession(durationSeconds: 300, typeId: "break", startDate: Date())
        stats.recordBreakSession(durationSeconds: 180, typeId: "needs", startDate: Date())
        stats.recordBreakSession(durationSeconds: 120, typeId: "move", startDate: Date())

        XCTAssertEqual(stats.minutes(for: "move"), 12)
        XCTAssertEqual(stats.minutes(for: "break"), 5)
        XCTAssertEqual(stats.minutes(for: "needs"), 3)
        XCTAssertEqual(stats.totalBreakSeconds, 1200)
        XCTAssertEqual(stats.breakSessionsCompleted, 4)
    }

    func testLegacyTypeIdsMapOntoCurrentTypes() {
        var stats = DailyStats.empty()
        stats.recordFocusSession(durationSeconds: 1500, standingSeconds: 0, typeId: "focus", startDate: Date())
        stats.recordFocusSession(durationSeconds: 1800, standingSeconds: 0, typeId: "meeting_focus", startDate: Date())
        stats.recordBreakSession(durationSeconds: 600, typeId: "active", startDate: Date())
        stats.recordBreakSession(durationSeconds: 300, typeId: "stretch", startDate: Date())
        stats.recordBreakSession(durationSeconds: 300, typeId: "relax", startDate: Date())

        XCTAssertEqual(stats.minutes(for: "focus"), 25)
        XCTAssertEqual(stats.minutes(for: "meeting"), 30)
        XCTAssertEqual(stats.minutes(for: "move"), 15) // active + stretch
        XCTAssertEqual(stats.minutes(for: "needs"), 5) // relax
    }

    /// The Music.app playlist feature is gone, and so are the fields that
    /// carried it. Stored files still hold them, so decoding has to ignore
    /// them rather than fail — which is what makes the removal safe without a
    /// migration.
    func testDecodesStoredDataStillCarryingRemovedMusicFields() throws {
        let json = Data("""
        {"date":"2026-08-01","focusSessionsCompleted":2,"totalFocusSeconds":3600,
         "totalMusicSeconds":1800,
         "sessionLog":[{"id":"\(UUID().uuidString)","category":"music",
                        "durationSeconds":1800,
                        "startDate":0,"endDate":1800}]}
        """.utf8)
        let stats = try JSONDecoder().decode(DailyStats.self, from: json)
        XCTAssertEqual(stats.focusSessionsCompleted, 2)
        XCTAssertEqual(stats.sessionLog.count, 1)
        // And the session logged under the retired "music" type still lands on
        // Media rather than becoming an unknown type.
        XCTAssertEqual(stats.minutes(for: "media"), 30)
    }

    func testSessionTypeConfigDecodesWithoutRemovedMusicFields() throws {
        let json = Data("""
        {"id":"focus","name":"Focus","icon":"cursorarrow","colorName":"orange",
         "mode":"focus","musicEnabled":true,"musicPlaylist":"Deep Work",
         "sortOrder":0}
        """.utf8)
        let config = try JSONDecoder().decode(SessionTypeConfig.self, from: json)
        XCTAssertEqual(config.id, "focus")
        XCTAssertEqual(config.name, "Focus")
    }

    // MARK: - Standalone entries

    /// A note has no duration, so a length-based prune would delete every one
    /// of them on the next launch.
    func testNotesSurviveTheShortSessionPrune() {
        var stats = DailyStats(date: DailyStats.todayKey())
        stats.recordNote(SessionReflection(mood: .great, notes: "a thought"))
        stats.recordFocusSession(durationSeconds: 30, standingSeconds: 0,
                                 typeId: "focus", startDate: Date())

        let pruned = stats.pruneShortSessions(maxSeconds: 120) { _ in .focus }

        XCTAssertTrue(pruned, "the 30s session should still go")
        XCTAssertEqual(stats.sessionLog.count, 1)
        XCTAssertTrue(stats.sessionLog[0].isNote)
    }

    /// It isn't a session, so nothing that counts sessions or time may move.
    func testNoteDoesNotCountAsASession() {
        var stats = DailyStats(date: DailyStats.todayKey())
        stats.recordNote(SessionReflection(notes: "thinking"))

        XCTAssertEqual(stats.totalSessions, 0)
        XCTAssertEqual(stats.focusSessionsCompleted, 0)
        XCTAssertEqual(stats.breakSessionsCompleted, 0)
        XCTAssertEqual(stats.totalFocusSeconds, 0)
        XCTAssertEqual(stats.minutes(for: "focus"), 0)
    }

    func testNoteKeepsWhatWasWrittenAndWhen() {
        var stats = DailyStats(date: DailyStats.todayKey())
        let at = Date().addingTimeInterval(-600)
        let entry = stats.recordNote(
            SessionReflection(mood: .low, feelings: ["Tired"], notes: "flagging"),
            at: at
        )

        XCTAssertEqual(entry.startDate, at)
        XCTAssertEqual(entry.endDate, at, "a note is an instant, not a span")
        XCTAssertEqual(entry.durationSeconds, 0)
        XCTAssertEqual(entry.reflection?.notes, "flagging")
        XCTAssertEqual(entry.reflection?.mood, .low)
    }

    /// It rides in the session log, so it has to survive the trip a session
    /// makes — and old entries, which have no isNote key, must still decode.
    func testNoteRoundTripsAndLegacyEntriesDefaultToSession() throws {
        var stats = DailyStats(date: DailyStats.todayKey())
        stats.recordNote(SessionReflection(notes: "keep me"))
        let decoded = try JSONDecoder().decode(
            DailyStats.self, from: JSONEncoder().encode(stats)
        )
        XCTAssertTrue(decoded.sessionLog[0].isNote)
        XCTAssertEqual(decoded.sessionLog[0].reflection?.notes, "keep me")

        let legacy = Data(#"{"id":"\#(UUID().uuidString)","category":"focus","durationSeconds":900,"startDate":0,"endDate":900}"#.utf8)
        XCTAssertFalse(try JSONDecoder().decode(SessionEntry.self, from: legacy).isNote)
    }

    /// The grid paints spans. A note has none, and no type to paint with.
    func testNoteDoesNotPaintTheDayGrid() {
        let day = Calendar.current.startOfDay(for: Date())
        let note = SessionEntry.note(
            reflection: SessionReflection(notes: "hi"),
            at: day.addingTimeInterval(10 * 3600)
        )
        let blocks = DayTimeline.blockTypes(for: day, log: [note], activeSession: nil)
        XCTAssertTrue(blocks.allSatisfy { $0 == nil })
    }

    func testTotalSittingSeconds() {
        var stats = DailyStats.empty()
        stats.recordFocusSession(durationSeconds: 3600, standingSeconds: 600, typeId: "focus", startDate: Date())

        XCTAssertEqual(stats.totalSittingSeconds, 3000)
        XCTAssertEqual(stats.totalSittingMinutes, 50)
    }

    func testTotalSittingSecondsNeverNegative() {
        var stats = DailyStats.empty()
        // Edge case: standing exceeds focus (shouldn't happen, but guard against it)
        stats.totalFocusSeconds = 100
        stats.totalStandingSeconds = 200
        XCTAssertEqual(stats.totalSittingSeconds, 0)
    }

    func testSitStandRatio() {
        var stats = DailyStats.empty()
        stats.recordFocusSession(durationSeconds: 3600, standingSeconds: 600, typeId: "focus", startDate: Date())

        // sitting = 3000, standing = 600 -> ratio = 5.0
        let ratio = stats.sitStandRatio
        XCTAssertNotNil(ratio)
        XCTAssertEqual(ratio!, 5.0, accuracy: 0.01)
    }

    func testSitStandRatioNilWhenNoStanding() {
        let stats = DailyStats.empty()
        XCTAssertNil(stats.sitStandRatio)
    }

    func testTodayKey() {
        let key = DailyStats.todayKey()
        // Should be in yyyy-MM-dd format
        let parts = key.split(separator: "-")
        XCTAssertEqual(parts.count, 3)
        XCTAssertEqual(parts[0].count, 4) // year
        XCTAssertEqual(parts[1].count, 2) // month
        XCTAssertEqual(parts[2].count, 2) // day
    }

    func testCodable() throws {
        var stats = DailyStats.empty()
        stats.recordFocusSession(durationSeconds: 1500, standingSeconds: 300, typeId: "focus", startDate: Date())
        stats.recordBreakSession(durationSeconds: 600, typeId: "active", startDate: Date())
        stats.recordBreakSession(durationSeconds: 300, typeId: "stretch", startDate: Date())

        let data = try JSONEncoder().encode(stats)
        let decoded = try JSONDecoder().decode(DailyStats.self, from: data)

        XCTAssertEqual(stats, decoded)
    }

    func testCodableBackwardCompatibility() throws {
        // Simulate old data without the new per-category fields
        let oldJSON = """
        {
            "date": "\(DailyStats.todayKey())",
            "focusSessionsCompleted": 2,
            "breakSessionsCompleted": 1,
            "totalFocusSeconds": 3000,
            "totalBreakSeconds": 300,
            "totalStandingSeconds": 600
        }
        """
        let data = oldJSON.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(DailyStats.self, from: data)

        XCTAssertEqual(decoded.focusSessionsCompleted, 2)
        XCTAssertEqual(decoded.totalBreakSeconds, 300)
        // New fields should default to 0
        XCTAssertEqual(decoded.activeBreakSeconds, 0)
        XCTAssertEqual(decoded.stretchBreakSeconds, 0)
        XCTAssertEqual(decoded.relaxBreakSeconds, 0)
    }
}

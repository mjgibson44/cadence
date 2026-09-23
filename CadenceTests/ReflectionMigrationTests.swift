import XCTest
@testable import Cadence

/// Everything written under the old questionnaire — an overall mood, feeling
/// and health chips, and a meal's ingredients and how it sat — has to come
/// back as text now that the forms ask one question. Nothing may be dropped,
/// and nothing may throw: a failed decode takes the whole day's log with it.
final class ReflectionMigrationTests: XCTestCase {

    private func decode(_ json: String) throws -> SessionReflection {
        try JSONDecoder().decode(SessionReflection.self, from: Data(json.utf8))
    }

    // MARK: - Joining

    func testPiecesAreSeparatedByPeriods() {
        XCTAssertEqual(SessionReflection.joined(["Tired", "Stuck"]), "Tired. Stuck")
    }

    func testBlankPiecesAreDropped() {
        XCTAssertEqual(SessionReflection.joined(["", "  ", "Tired", "\n"]), "Tired")
        XCTAssertEqual(SessionReflection.joined([]), "")
    }

    /// A piece that already closed itself shouldn't gain a second full stop.
    func testPiecesThatEndInPunctuationKeepIt() {
        XCTAssertEqual(SessionReflection.joined(["Went well.", "Again"]), "Went well. Again")
        XCTAssertEqual(SessionReflection.joined(["Did it!", "Twice?", "Yes"]),
                       "Did it! Twice? Yes")
    }

    // MARK: - Old answers

    func testTheQuestionnairesAnswersBecomeText() throws {
        let decoded = try decode("""
        {"mood":"low","feelings":["Tired","Stuck"],"health":["Headache"],
         "notes":"rough one"}
        """)
        XCTAssertEqual(decoded.notes, "Low. Tired. Stuck. Headache. rough one")
    }

    /// The meal's answers lead, the way the entry used to be laid out.
    func testAMealsAnswersBecomeText() throws {
        let decoded = try decode("""
        {"notes":"Rice bowl",
         "food":{"meal":"Lunch","ingredients":["Tofu","Broccoli"],
                 "before":["Hungry"],"after":["Tired"]}}
        """)
        XCTAssertEqual(decoded.notes, "Lunch. Tofu. Broccoli. Hungry. Tired. Rice bowl")
    }

    func testAnEntryThatOnlyEverHadANoteIsUntouched() throws {
        XCTAssertEqual(try decode(#"{"notes":"just a thought"}"#).notes, "just a thought")
    }

    /// Partial JSON must read as "nothing said" rather than throwing.
    func testPartialJSONDecodes() throws {
        XCTAssertEqual(try decode(#"{"feelings":["Angry"]}"#).notes, "Angry")
        XCTAssertEqual(try decode("{}").notes, "")
    }

    /// Once a migrated reflection is saved, the questionnaire's keys are gone
    /// for good — a second decode must not double anything up.
    func testMigrationIsNotRepeatedOnTheNextSave() throws {
        let once = try decode(#"{"mood":"great","notes":"fine"}"#)
        let twice = try JSONDecoder().decode(
            SessionReflection.self, from: JSONEncoder().encode(once)
        )
        XCTAssertEqual(twice.notes, "Great. fine")
    }

    // MARK: - Nights

    func testASleepEntrysSymptomsBecomeText() throws {
        let decoded = try JSONDecoder().decode(SleepEntry.self, from: Data("""
        {"dateKey":"2026-09-20","bedMinutes":-150,"wakeMinutes":420,
         "symptoms":["Restless","Woke Up Early"],"notes":"short one"}
        """.utf8))
        XCTAssertEqual(decoded.notes, "Restless. Woke Up Early. short one")
        XCTAssertEqual(decoded.bedMinutes, -150)
        XCTAssertEqual(decoded.wakeMinutes, 420)
    }

    func testANightWithNothingButTimesIsNotEmpty() {
        XCTAssertFalse(SleepEntry(dateKey: "2026-09-20", bedMinutes: -150, wakeMinutes: 420).isEmpty)
        XCTAssertTrue(SleepEntry(dateKey: "2026-09-20", bedMinutes: nil, wakeMinutes: nil).isEmpty)
    }

    // MARK: - Filing

    /// Meals and moods are one kind of entry now: whatever is written files as
    /// a standalone entry that costs the day no time.
    @MainActor
    func testAnEntryFilesAmongTheDaysEntries() throws {
        let state = AppState(statsStore: StatsStore(persisted: false),
                             habitStore: HabitStore(persisted: false),
                             sleepStore: SleepStore(persisted: false),
                             sessionTypeStore: SessionTypeStore(persisted: false))
        state.beginNewEntry()
        state.saveReflection(SessionReflection(notes: "Rice bowl"))

        let entry = try XCTUnwrap(state.statsStore.today.sessionLog.first)
        XCTAssertTrue(entry.isNote)
        XCTAssertEqual(entry.reflection?.notes, "Rice bowl")
        XCTAssertEqual(entry.durationSeconds, 0)
        XCTAssertEqual(state.statsStore.today.totalSessions, 0)
        XCTAssertEqual(DaySummary.kind(of: entry, types: state.sessionTypeStore).name, "Entry")
    }

    /// An entry written up after the fact files at the time it happened, so it
    /// sorts into its real place in the day.
    @MainActor
    func testABackdatedEntryFilesAtItsOwnTime() throws {
        let state = AppState(statsStore: StatsStore(persisted: false),
                             habitStore: HabitStore(persisted: false),
                             sleepStore: SleepStore(persisted: false),
                             sessionTypeStore: SessionTypeStore(persisted: false))
        state.beginNewEntry()
        let earlier = Date().addingTimeInterval(-3 * 3600)
        state.saveReflection(SessionReflection(notes: "Lunch"), at: earlier)

        let entry = try XCTUnwrap(state.statsStore.today.sessionLog.first)
        XCTAssertEqual(entry.startDate.timeIntervalSince1970,
                       earlier.timeIntervalSince1970, accuracy: 0.5)
    }

    @MainActor
    func testAnEmptyEntryFilesNothing() {
        let state = AppState(statsStore: StatsStore(persisted: false),
                             habitStore: HabitStore(persisted: false),
                             sleepStore: SleepStore(persisted: false),
                             sessionTypeStore: SessionTypeStore(persisted: false))
        state.beginNewEntry()
        state.saveReflection(SessionReflection(notes: "   "))
        XCTAssertTrue(state.statsStore.today.sessionLog.isEmpty)
    }
}

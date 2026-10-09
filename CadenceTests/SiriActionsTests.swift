import XCTest
@testable import Cadence

/// What the Siri and Shortcuts actions do to the stores — the intents
/// themselves are thin wrappers over these.
final class SiriActionsTests: XCTestCase {

    private let activeSessionKey = "cadence.activeSession"

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: activeSessionKey)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: activeSessionKey)
        super.tearDown()
    }

    private func makeState() -> AppState {
        AppState(statsStore: StatsStore(persisted: false),
                 habitStore: HabitStore(persisted: false),
                 sleepStore: SleepStore(persisted: false),
                 sessionTypeStore: SessionTypeStore(persisted: false),
                 preferences: PreferencesStore(persisted: false),
                 dayContextStore: DayContextStore(persisted: false),
                 pilotLog: PilotLog(fileURL: nil))
    }

    private func time(_ hour: Int, _ minute: Int, on day: Date = Date()) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }

    // MARK: - Entries

    func testAnEntryFilesAsANote() {
        let state = makeState()
        XCTAssertTrue(state.addEntry("  Stomach tight since dinner  "))
        let notes = state.statsStore.today.sessionLog.filter(\.isNote)
        XCTAssertEqual(notes.count, 1)
        XCTAssertEqual(notes.first?.reflection?.notes, "Stomach tight since dinner")
    }

    func testNothingSaidFilesNothing() {
        let state = makeState()
        XCTAssertFalse(state.addEntry("   "))
        XCTAssertTrue(state.statsStore.today.sessionLog.isEmpty)
    }

    // MARK: - Sleep

    /// "11pm" is the evening before the morning it's logged on, and the
    /// times land on the sheet's quarter hours.
    func testLoggedSleepReadsTheClockTimes() {
        let state = makeState()
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        let entry = state.logSleep(bedtime: time(23, 10, on: tomorrow), wake: time(7, 20))
        XCTAssertEqual(entry.dateKey, DayRows.key(for: Date()))
        XCTAssertEqual(entry.bedMinutes, -60)
        XCTAssertEqual(entry.wakeMinutes, 7 * 60 + 15)
        XCTAssertEqual(state.sleepStore.entry(for: entry.dateKey), entry)
    }

    func testOneEndLeavesTheOtherAsItWas() {
        let state = makeState()
        state.logSleep(bedtime: time(22, 30), wake: nil)
        let entry = state.logSleep(bedtime: nil, wake: time(6, 45))
        XCTAssertEqual(entry.bedMinutes, -90)
        XCTAssertEqual(entry.wakeMinutes, 6 * 60 + 45)
    }

    /// Going to bed at night files against tomorrow morning; after midnight,
    /// against this one.
    func testGoingToBedFilesAgainstTheMorningAhead() {
        let state = makeState()
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        XCTAssertEqual(state.noteBedtime(at: time(22, 0)).dateKey, DayRows.key(for: tomorrow))
        let late = state.noteBedtime(at: time(0, 30))
        XCTAssertEqual(late.dateKey, DayRows.key(for: Date()))
        XCTAssertEqual(late.bedMinutes, 30)
    }

    func testTimesOutsideTheWindowsArePulledToTheirEdges() {
        XCTAssertEqual(SleepEntry.minutes(clock: 18 * 60, in: SleepEntry.nightWindow), -240)
        XCTAssertEqual(SleepEntry.minutes(clock: 13 * 60, in: SleepEntry.morningWindow), 705)
    }

    func testSpokenSleepSaysWhatWasStored() {
        let entry = SleepEntry(dateKey: "2026-10-09", bedMinutes: -60, wakeMinutes: 7 * 60 + 15)
        XCTAssertEqual(SpokenSleep.summary(of: entry),
                       "Logged bed at 11:00pm and up at 7:15am, 8 hours 15 minutes.")
        XCTAssertEqual(SpokenSleep.duration(minutes: 60), "1 hour")
        XCTAssertEqual(SpokenSleep.duration(minutes: 1), "1 minute")
    }

    // MARK: - Habits

    func testCheckingOffAHabitTicksToday() throws {
        let state = makeState()
        let id = state.habitStore.add(name: "Stretch")
        state.setHabit(id, done: true)
        XCTAssertTrue(state.habitStore.isCompleted(id, on: DayRows.key(for: Date())))
        state.setHabit(id, done: false)
        XCTAssertFalse(state.habitStore.isCompleted(id, on: DayRows.key(for: Date())))
    }

    // MARK: - Sessions

    func testStartingASessionRunsItForTheLengthAsked() throws {
        let state = makeState()
        XCTAssertTrue(state.startSession(typeId: "focus", minutes: 25))
        let session = try XCTUnwrap(state.activeSession)
        XCTAssertEqual(session.typeId, "focus")
        XCTAssertEqual(session.totalDuration, 25 * 60)
        state.endSession()
        XCTAssertNil(state.activeSession)
    }

    func testAnUnknownTypeStartsNothing() {
        let state = makeState()
        XCTAssertFalse(state.startSession(typeId: "nope", minutes: 25))
        XCTAssertNil(state.activeSession)
    }
}

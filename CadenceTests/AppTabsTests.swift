import XCTest
@testable import Cadence

/// The tab bar's pages, what + offers, the Day's sections, and the
/// Notes page's archive of everything written.
final class AppTabsTests: XCTestCase {

    private let types = SessionTypeStore(persisted: false)

    private func day(_ key: String) -> Date { DayRows.date(for: key)! }

    private func note(_ text: String, on key: String, hour: Double, typeId: String = "focus",
                      isNote: Bool = false) -> SessionEntry {
        let start = day(key).addingTimeInterval(hour * 3600)
        return SessionEntry(id: UUID(), category: typeId, durationSeconds: 1800,
                            startDate: start, endDate: start.addingTimeInterval(1800),
                            reflection: SessionReflection(notes: text), isNote: isNote)
    }

    private func stats(_ key: String, _ entries: [SessionEntry]) -> DailyStats {
        var stats = DailyStats(date: key)
        stats.sessionLog = entries
        return stats
    }

    @MainActor
    private func makeState(_ preferences: PreferencesStore = PreferencesStore(persisted: false)) -> AppState {
        AppState(statsStore: StatsStore(persisted: false), habitStore: HabitStore(persisted: false),
                 sleepStore: SleepStore(persisted: false),
                 sessionTypeStore: SessionTypeStore(persisted: false), preferences: preferences)
    }

    // MARK: - Tabs

    func testTheTabsAreHomeAndTheDay() {
        let preferences = PreferencesStore(persisted: false)
        XCTAssertEqual(AppMode.tabs(preferences), [.home, .day])
        preferences.habitsEnabled = false
        XCTAssertEqual(AppMode.tabs(preferences), [.home, .day])
        XCTAssertFalse(AppMode.habit.isTab, "the habits open from Home")
        XCTAssertFalse(AppMode.sleep.isTab, "the nights open from Home")
    }

    func testTheDaysSectionsFollowThePartsSwitchedOn() {
        let preferences = PreferencesStore(persisted: false)
        XCTAssertEqual(DaySection.available(preferences), [.sessions, .habits, .notes, .sleep])
        XCTAssertEqual(DaySection.available(preferences, isToday: true),
                       [.planner, .sessions, .habits, .notes, .sleep], "the planner heads today")
        preferences.sleepEnabled = false
        preferences.habitsEnabled = false
        XCTAssertEqual(DaySection.available(preferences), [.sessions, .notes])
    }

    // MARK: - +

    @MainActor
    func testPlusOffersQuickSessionsThenTheSameFiveThingsEverywhere() {
        let preferences = PreferencesStore(persisted: false)
        preferences.focusBlockMinutes = 45
        preferences.breakBlockMinutes = 15
        let state = makeState(preferences)
        state.sessionTypeStore.addType()
        let groups = AddMenuItem.groups(state)
        XCTAssertEqual(groups.map { $0.map(\.title) },
                       [["Focus", "Break", "Eat", "Move"],
                        ["Day Planner", "End My Day", "Last Night's Sleep", "New Session", "New Note"]],
                       "an added type starts from New Session, not the quick list")
        XCTAssertEqual(groups[0].map(\.detail), ["45m", "10m", "45m", "45m"])
    }

    @MainActor
    func testEndMyDayFromPlusEndsTheDayAndLeavesTheMenu() {
        let state = makeState()
        AddMenuItem.all(state).first { $0.title == "End My Day" }?.action()
        XCTAssertTrue(state.isDayEnded)
        XCTAssertFalse(AddMenuItem.all(state).map(\.title).contains("End My Day"))
    }

    @MainActor
    func testAQuickSessionFromPlusStartsAtOnce() {
        let state = makeState()
        AddMenuItem.quickSessions(state).first { $0.title == "Move" }?.action()
        XCTAssertEqual(state.activeSession?.typeId, "move")
    }

    @MainActor
    func testPlusKeepsOneDayPlannerItemWhateverTheDaysState() {
        let state = makeState()
        let now = Date()
        state.startDayPlanner(as: .home, now: now)
        XCTAssertEqual(AddMenuItem.all(state).map(\.title).filter { $0 == "Day Planner" }.count, 1)
        state.endDay(now: now)
        XCTAssertEqual(AddMenuItem.all(state).map(\.title).filter { $0 == "Day Planner" }.count, 1)
    }

    @MainActor
    func testAPartSwitchedOffLeavesThePlusMenu() {
        let preferences = PreferencesStore(persisted: false)
        preferences.sleepEnabled = false
        preferences.sessionsEnabled = false
        let titles = AddMenuItem.all(makeState(preferences)).map(\.title)
        XCTAssertFalse(titles.contains("Last Night's Sleep"))
        XCTAssertFalse(titles.contains("Day Planner"))
        XCTAssertFalse(titles.contains("End My Day"))
        XCTAssertFalse(titles.contains("New Session"))
        XCTAssertFalse(titles.contains("Focus"), "no quick sessions without sessions")
        XCTAssertEqual(titles, ["New Note"])
    }

    // MARK: - Day planner

    @MainActor
    func testThePlannersStatusFollowsTheDay() {
        let preferences = PreferencesStore(persisted: false)
        preferences.runsDayHere = true
        let state = makeState(preferences)
        let now = Date()
        XCTAssertEqual(state.dayPlannerStatus(now: now), .notStarted)

        state.startDayPlanner(as: .home, endMinute: 17 * 60, now: now)
        XCTAssertEqual(state.dayPlannerStatus(now: now), .running(untilMinute: 17 * 60))

        let later = now.addingTimeInterval(3600)
        state.pausePilot(until: later)
        XCTAssertEqual(state.dayPlannerStatus(now: now), .paused(until: later))
        state.resumePilot()

        state.endDay(now: now)
        XCTAssertEqual(state.dayPlannerStatus(now: now), .ended(at: now))

        // Starting again from the planner brings an ended day back.
        state.startDayPlanner(as: .home, endMinute: 17 * 60, now: now)
        XCTAssertEqual(state.dayPlannerStatus(now: now), .running(untilMinute: 17 * 60))
    }

    @MainActor
    func testStartingThePlannerTurnsItOnWhereItWasOff() {
        let preferences = PreferencesStore(persisted: false)
        preferences.runsDayHere = false
        preferences.autopilotLevel = .off
        let state = makeState(preferences)
        XCTAssertTrue(state.startingPlannerTurnsItOn)

        state.startDayPlanner(as: .office)

        XCTAssertTrue(preferences.runsDayHere)
        XCTAssertNotEqual(preferences.autopilotLevel, .off)
        XCTAssertFalse(state.startingPlannerTurnsItOn)
        if case .running = state.dayPlannerStatus() {} else {
            XCTFail("expected the planner running, got \(state.dayPlannerStatus())")
        }
    }

    // MARK: - Quick sessions

    @MainActor
    func testQuickSessionsAreTheEverydayTypesAtTheirUsualLengths() {
        let preferences = PreferencesStore(persisted: false)
        preferences.focusBlockMinutes = 45
        preferences.breakBlockMinutes = 15
        let state = makeState(preferences)
        let types = state.quickSessionTypes
        XCTAssertEqual(types.map(\.id), ["focus", "break", "eat", "move"])
        let minutes = Dictionary(uniqueKeysWithValues: types.map { ($0.id, state.defaultMinutes(for: $0)) })
        XCTAssertEqual(minutes["focus"], 45)
        XCTAssertEqual(minutes["break"], 10, "the quick break, whatever the planner's break block")
        XCTAssertEqual(minutes["move"], 45)
        XCTAssertEqual(minutes["eat"], 45, "the ideal day's lunch")
    }

    @MainActor
    func testAQuickSessionStartsAtOnce() {
        let state = makeState()
        let breakType = state.quickSessionTypes.first { $0.id == "break" }!
        state.startQuickSession(breakType)
        XCTAssertEqual(state.activeSession?.typeId, "break")
        XCTAssertEqual(state.activeSession.map { Int($0.totalDuration / 60) },
                       state.defaultMinutes(for: breakType))
    }

    // MARK: - Session types

    func testResettingTypesBringsBackTheDefaultsAndDropsAddedOnes() {
        let store = SessionTypeStore(persisted: false)
        store.addType()
        var focus = store.config(for: "focus")!
        focus.name = "Deep work"
        store.update(focus)
        store.delete(id: "break")

        store.resetToDefaults()

        XCTAssertEqual(store.orderedTypes.map(\.id), SessionTypeConfig.defaultTypes.map(\.id))
        XCTAssertEqual(store.config(for: "focus")?.name, "Focus")
    }

    // MARK: - Notes

    func testNotesAreEveryDaysNewestDayFirstWithTheNightsAhead() {
        let days = NotesArchive.days(
            statsDays: [
                stats("2026-10-10", [note("older", on: "2026-10-10", hour: 9)]),
                stats("2026-10-12", [note("later", on: "2026-10-12", hour: 15),
                                     note("earlier", on: "2026-10-12", hour: 9, isNote: true)]),
                // A day with a session and nothing written on it has no notes.
                stats("2026-10-11", [note("", on: "2026-10-11", hour: 9)]),
            ],
            sleepEntries: [
                "2026-10-12": SleepEntry(dateKey: "2026-10-12", bedMinutes: -60, wakeMinutes: 420,
                                         notes: "slept well"),
                // A night written about on a day with no sessions still counts.
                "2026-10-09": SleepEntry(dateKey: "2026-10-09", bedMinutes: nil, wakeMinutes: nil,
                                         notes: "restless"),
            ])
        XCTAssertEqual(days.map(\.key), ["2026-10-12", "2026-10-10", "2026-10-09"])
        XCTAssertEqual(days[0].notes.map(\.text), ["slept well", "earlier", "later"])
        XCTAssertEqual(days[2].notes.map(\.text), ["restless"])
    }

    func testSearchingNotesKeepsTheDaysThatMatch() {
        let days = NotesArchive.days(
            statsDays: [
                stats("2026-10-12", [note("walked to the park", on: "2026-10-12", hour: 9),
                                     note("read a book", on: "2026-10-12", hour: 12)]),
                stats("2026-10-11", [note("cooked dinner", on: "2026-10-11", hour: 18)]),
            ],
            sleepEntries: [:])
        let kind = { (entry: SessionEntry) in DaySummary.kind(of: entry, types: self.types) }

        let park = NotesArchive.filtered(days, query: "PARK", kind: kind)
        XCTAssertEqual(park.map(\.key), ["2026-10-12"])
        XCTAssertEqual(park[0].notes.map(\.text), ["walked to the park"])

        XCTAssertTrue(NotesArchive.filtered(days, query: "nowhere", kind: kind).isEmpty)
        XCTAssertEqual(NotesArchive.filtered(days, query: "  ", kind: kind).count, 2,
                       "an empty search keeps every note")
    }
}

extension AppTabsTests {
    /// The Day page's arrows step a day at a time and stop at today; the Day
    /// tab goes back to today from anywhere.
    @MainActor
    func testTheArrowsStepADayAndStopAtToday() {
        let state = makeState()
        let today = Calendar.current.startOfDay(for: Date())
        state.stepDay(by: -1)
        state.stepDay(by: -1)
        XCTAssertEqual(state.selectedDay, Calendar.current.date(byAdding: .day, value: -2, to: today))
        state.stepDay(by: 1)
        state.stepDay(by: 1)
        state.stepDay(by: 1)
        XCTAssertEqual(state.selectedDay, today)
        XCTAssertTrue(state.isSelectedDayToday)

        state.stepDay(by: -5)
        state.showTab(.day)
        XCTAssertTrue(state.isSelectedDayToday)
    }
}

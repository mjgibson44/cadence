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

    func testTheTabsFollowThePartsSwitchedOn() {
        let preferences = PreferencesStore(persisted: false)
        XCTAssertEqual(AppMode.tabs(preferences), [.home, .day, .habit])
        preferences.habitsEnabled = false
        XCTAssertEqual(AppMode.tabs(preferences), [.home, .day])
        XCTAssertFalse(AppMode.sleep.isTab, "the nights open from Home")
    }

    func testTheDaysSectionsFollowThePartsSwitchedOn() {
        let preferences = PreferencesStore(persisted: false)
        XCTAssertEqual(DaySection.available(preferences), [.sessions, .habits, .notes, .sleep])
        preferences.sleepEnabled = false
        preferences.habitsEnabled = false
        XCTAssertEqual(DaySection.available(preferences), [.sessions, .notes])
    }

    // MARK: - +

    @MainActor
    func testPlusOffersTheSameFourThingsEverywhere() {
        let state = makeState()
        let titles = AddMenuItem.all(state).map(\.title)
        let adds = ["Last Night's Sleep", "Today's Habits", "New Session", "New Note"]
        XCTAssertEqual(titles.filter(adds.contains), adds)
    }

    @MainActor
    func testAPartSwitchedOffLeavesThePlusMenu() {
        let preferences = PreferencesStore(persisted: false)
        preferences.sleepEnabled = false
        preferences.habitsEnabled = false
        let titles = AddMenuItem.all(makeState(preferences)).map(\.title)
        XCTAssertFalse(titles.contains("Last Night's Sleep"))
        XCTAssertFalse(titles.contains("Today's Habits"))
        XCTAssertTrue(titles.contains("New Note"))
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

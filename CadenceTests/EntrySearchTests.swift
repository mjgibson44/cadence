import SwiftUI
import XCTest
@testable import Cadence

/// The search over every day's entries: what it finds, what it refuses, how
/// it orders and highlights — and the swipe that pages between periods.
final class EntrySearchTests: XCTestCase {

    private let types = SessionTypeStore(persisted: false)

    private func day(_ key: String) -> Date { DayRows.date(for: key)! }

    private func entry(_ typeId: String = "focus", on key: String, hour: Double = 9, minutes: Double = 45,
                       reflection: SessionReflection? = nil) -> SessionEntry {
        let start = day(key).addingTimeInterval(hour * 3600)
        return SessionEntry(id: UUID(), category: typeId, durationSeconds: minutes * 60,
                            startDate: start, endDate: start.addingTimeInterval(minutes * 60),
                            reflection: reflection)
    }

    private func stats(_ key: String, _ entries: [SessionEntry]) -> DailyStats {
        var stats = DailyStats(date: key)
        stats.sessionLog = entries
        return stats
    }

    private func search(_ query: String, days: [DailyStats], sleep: [String: SleepEntry] = [:],
                        limit: Int = EntrySearch.defaultLimit) -> SearchResults {
        EntrySearch.results(query: query, days: days, sleepEntries: sleep,
                            kind: { DaySummary.kind(of: $0, types: types) }, limit: limit)
    }

    // MARK: - Matching

    func testABlankQueryFindsNothing() {
        let days = [stats("2026-08-20", [entry(on: "2026-08-20",
                                              reflection: SessionReflection(notes: "anything"))])]
        XCTAssertEqual(search("", days: days), .empty)
        XCTAssertEqual(search("   ", days: days), .empty)
    }

    func testMatchesANoteInAnyCase() {
        let noted = entry(on: "2026-08-20", reflection: SessionReflection(notes: "Stuck on the sync bug."))
        let quiet = entry(on: "2026-08-20", hour: 14)
        let results = search("SYNC", days: [stats("2026-08-20", [noted, quiet])])
        XCTAssertEqual(results.hits.map(\.id), [noted.id.uuidString])
    }

    /// The chips picked on a form are text too.
    func testMatchesTheTags() {
        let feeling = entry(on: "2026-08-20", reflection: SessionReflection(feelings: ["Tired"]))
        let health = entry(on: "2026-08-20", hour: 11, reflection: SessionReflection(health: ["Headache"]))
        let meal = SessionEntry.note(
            reflection: SessionReflection(food: FoodLog(meal: "Lunch", ingredients: ["Chickpeas"])),
            at: day("2026-08-20").addingTimeInterval(12.5 * 3600)
        )
        let days = [stats("2026-08-20", [feeling, health, meal])]

        XCTAssertEqual(search("tired", days: days).hits.map(\.id), [feeling.id.uuidString])
        XCTAssertEqual(search("headache", days: days).hits.map(\.id), [health.id.uuidString])
        XCTAssertEqual(search("chickpea", days: days).hits.map(\.id), [meal.id.uuidString])
        XCTAssertEqual(search("lunch", days: days).hits.map(\.id), [meal.id.uuidString])
    }

    /// A session type's name is on its row, so it can be searched for too.
    func testMatchesASessionTypeByName() {
        let focus = entry("focus", on: "2026-08-20")
        let meeting = entry("meeting", on: "2026-08-20", hour: 11)
        let results = search("focus", days: [stats("2026-08-20", [focus, meeting])])
        XCTAssertEqual(results.hits.map(\.id), [focus.id.uuidString])
        XCTAssertEqual(results.hits.first?.name, "Focus")
    }

    func testEveryWordHasToMatch() {
        let both = entry(on: "2026-08-20",
                         reflection: SessionReflection(health: ["Headache"], notes: "sync bug again"))
        let one = entry(on: "2026-08-20", hour: 11, reflection: SessionReflection(notes: "sync bug"))
        let results = search("sync headache", days: [stats("2026-08-20", [both, one])])
        XCTAssertEqual(results.hits.map(\.id), [both.id.uuidString])
    }

    func testMatchesWithoutRegardToAccents() {
        let noted = entry(on: "2026-08-20", reflection: SessionReflection(notes: "Café with Ana"))
        XCTAssertEqual(search("cafe", days: [stats("2026-08-20", [noted])]).hits.count, 1)
    }

    func testMatchesANightsSymptomsAndNotes() {
        let night = SleepEntry(dateKey: "2026-08-20", bedMinutes: -90, wakeMinutes: 420,
                               symptoms: ["Restless"], notes: "Woke at 3 and lay there.")
        let sleep = ["2026-08-20": night]
        XCTAssertEqual(search("restless", days: [], sleep: sleep).hits.map(\.id), ["sleep|2026-08-20"])
        XCTAssertEqual(search("lay there", days: [], sleep: sleep).hits.count, 1)
        XCTAssertEqual(search("nightmare", days: [], sleep: sleep).hits.count, 0)
    }

    // MARK: - What a hit says

    func testAHitReadsLikeTheDayRow() {
        let noted = entry(on: "2026-08-20", hour: 9, minutes: 90, reflection: SessionReflection(
            mood: .meh, feelings: ["Tired"], notes: "Long one."
        ))
        let hit = search("tired", days: [stats("2026-08-20", [noted])]).hits[0]
        XCTAssertEqual(hit.time, "9:00-10:30")
        XCTAssertEqual(hit.details, ["Mood: Meh", "Feelings: Tired", "Long one."])
        XCTAssertEqual(hit.day, day("2026-08-20"))
        XCTAssertEqual(hit.dayKey, "2026-08-20")
    }

    /// A night with a wake time is the morning's Wakeup row; without one it
    /// is the night itself, at its bedtime.
    func testANightHitIsTheMorningWhenItHasOne() {
        let morning = EntrySearch.hit(
            for: SleepEntry(dateKey: "2026-08-20", bedMinutes: -90, wakeMinutes: 420, symptoms: ["Snoring"]),
            day: day("2026-08-20")
        )
        XCTAssertEqual(morning.name, "Wakeup")
        XCTAssertEqual(morning.icon, "sun.max")
        XCTAssertEqual(morning.time, "7:00")
        XCTAssertEqual(morning.details, ["Symptoms: Snoring"])

        let night = EntrySearch.hit(
            for: SleepEntry(dateKey: "2026-08-20", bedMinutes: -90, wakeMinutes: nil, notes: "Late."),
            day: day("2026-08-20")
        )
        XCTAssertEqual(night.name, "Sleep")
        XCTAssertEqual(night.icon, "moon")
        XCTAssertEqual(night.time, "10:30")
    }

    // MARK: - Order and limit

    func testNewestComesFirst() {
        let old = entry(on: "2026-08-18", reflection: SessionReflection(notes: "sync"))
        let mid = entry(on: "2026-08-19", reflection: SessionReflection(notes: "sync"))
        let new = entry(on: "2026-08-20", reflection: SessionReflection(notes: "sync"))
        let results = search("sync", days: [
            stats("2026-08-19", [mid]), stats("2026-08-20", [new]), stats("2026-08-18", [old]),
        ])
        XCTAssertEqual(results.hits.map(\.id), [new, mid, old].map(\.id.uuidString))
    }

    func testTheLimitReportsWhatItLeftOff() {
        let entries = (0..<5).map { entry(on: "2026-08-20", hour: Double(9 + $0),
                                          reflection: SessionReflection(notes: "sync")) }
        let results = search("sync", days: [stats("2026-08-20", entries)], limit: 3)
        XCTAssertEqual(results.hits.count, 3)
        XCTAssertEqual(results.hidden, 2)
        XCTAssertEqual(results.total, 5)
        XCTAssertEqual(SearchResultsList.countLabel(results), "5 matches")
        XCTAssertEqual(SearchResultsList.countLabel(SearchResults(hits: [results.hits[0]], hidden: 0)), "1 match")
    }

    // MARK: - Highlighting

    func testEveryOccurrenceIsFound() {
        let text = "Tired, then tired again"
        let ranges = EntrySearch.matchRanges(in: text, terms: ["tired"])
        XCTAssertEqual(ranges.map { String(text[$0]) }, ["Tired", "tired"])
    }

    func testOverlappingTermsHighlightOnce() {
        let text = "tired"
        let ranges = EntrySearch.matchRanges(in: text, terms: ["tire", "red"])
        XCTAssertEqual(ranges.map { String(text[$0]) }, ["tired"])
    }

    func testOnlyTheMatchWearsTheFill() {
        let highlighted = EntrySearch.highlighted("Feelings: Tired, Stuck", terms: ["tired"],
                                                  fill: Theme.highlight, ink: Theme.textPrimary)
        let texts = highlighted.runs.map { String(highlighted[$0.range].characters) }
        let filled = highlighted.runs.map {
            $0[AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self] != nil
        }
        XCTAssertEqual(texts, ["Feelings: ", "Tired", ", Stuck"])
        XCTAssertEqual(filled, [false, true, false])
    }

    func testNoMatchLeavesTheTextPlain() {
        let highlighted = EntrySearch.highlighted("Nothing here", terms: ["sync"],
                                                  fill: Theme.highlight, ink: Theme.textPrimary)
        XCTAssertEqual(String(highlighted.characters), "Nothing here")
        XCTAssertEqual(highlighted.runs.count, 1)
    }

    // MARK: - Opening a hit

    @MainActor
    func testAHitOpensItsDayOnTheDayPage() {
        let state = AppState(
            statsStore: StatsStore(persisted: false),
            habitStore: HabitStore(persisted: false),
            sleepStore: SleepStore(persisted: false),
            sessionTypeStore: SessionTypeStore(persisted: false)
        )
        state.mode = .month
        state.activePanel = .search
        let target = Calendar.current.date(byAdding: .day, value: -10, to: Date())!

        state.showDay(target)

        XCTAssertNil(state.activePanel)
        XCTAssertEqual(state.mode, .day)
        XCTAssertEqual(state.selectedDay, Calendar.current.startOfDay(for: target))
    }

    // MARK: - Swiping between periods

    func testASidewaysDragIsASwipe() {
        XCTAssertEqual(SwipeNavigation.step(translation: CGSize(width: -80, height: 5),
                                            predictedEnd: CGSize(width: -80, height: 5)), 1)
        XCTAssertEqual(SwipeNavigation.step(translation: CGSize(width: 80, height: -10),
                                            predictedEnd: CGSize(width: 80, height: -10)), -1)
    }

    func testAScrollOrAShortDragIsNot() {
        // Mostly vertical: the list was being scrolled.
        XCTAssertNil(SwipeNavigation.step(translation: CGSize(width: -60, height: 80),
                                          predictedEnd: CGSize(width: -60, height: 80)))
        // Sideways but timid, and not going anywhere.
        XCTAssertNil(SwipeNavigation.step(translation: CGSize(width: -30, height: 0),
                                          predictedEnd: CGSize(width: -40, height: 0)))
        XCTAssertNil(SwipeNavigation.step(translation: .zero, predictedEnd: .zero))
    }

    /// A quick flick hasn't travelled far when the finger lifts, but it was
    /// clearly on its way.
    func testAFlickCountsByWhereItWasHeading() {
        XCTAssertEqual(SwipeNavigation.step(translation: CGSize(width: -30, height: 2),
                                            predictedEnd: CGSize(width: -260, height: 10)), 1)
    }

    @MainActor
    func testASwipeStepsWhateverThePageShows() {
        let state = AppState(
            statsStore: StatsStore(persisted: false),
            habitStore: HabitStore(persisted: false),
            sleepStore: SleepStore(persisted: false),
            sessionTypeStore: SessionTypeStore(persisted: false)
        )
        let calendar = Calendar.current

        state.mode = .day
        XCTAssertTrue(state.stepSelectedPeriod(by: -1))
        XCTAssertEqual(state.selectedDay,
                       calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: Date())))
        XCTAssertTrue(state.stepSelectedPeriod(by: 1))
        XCTAssertTrue(state.isSelectedDayToday)

        state.mode = .week
        XCTAssertTrue(state.stepSelectedPeriod(by: -1))
        XCTAssertEqual(state.selectedWeekStart,
                       calendar.date(byAdding: .day, value: -7, to: WeekRows.start(ofWeekContaining: Date())))

        state.mode = .month
        XCTAssertTrue(state.stepSelectedPeriod(by: -1))
        XCTAssertEqual(state.selectedMonthStart,
                       calendar.date(byAdding: .month, value: -1, to: MonthRows.start(ofMonthContaining: Date())))

        state.mode = .year
        XCTAssertTrue(state.stepSelectedPeriod(by: -1))
        XCTAssertEqual(state.selectedYearStart,
                       calendar.date(byAdding: .year, value: -1, to: YearRows.start(ofYearContaining: Date())))
    }

    /// The page slides the way the swipe went, so a step records its
    /// direction — and one that goes nowhere leaves the last one standing,
    /// since nothing moved to have a direction.
    @MainActor
    func testAStepRemembersWhichWayItWent() {
        let state = AppState(
            statsStore: StatsStore(persisted: false),
            habitStore: HabitStore(persisted: false),
            sleepStore: SleepStore(persisted: false),
            sessionTypeStore: SessionTypeStore(persisted: false)
        )
        state.mode = .day

        XCTAssertTrue(state.stepSelectedPeriod(by: -1))
        XCTAssertEqual(state.periodStepDirection, -1)
        XCTAssertTrue(state.stepSelectedPeriod(by: 1))
        XCTAssertEqual(state.periodStepDirection, 1)
        // Back on today: the forward step is refused, and the direction it
        // would have gone is not recorded.
        XCTAssertFalse(state.stepSelectedPeriod(by: 1))
        XCTAssertEqual(state.periodStepDirection, 1)
        XCTAssertTrue(state.stepSelectedPeriod(by: -1))
        XCTAssertEqual(state.periodStepDirection, -1)
    }

    /// The present is the end of what's recorded: a forward swipe there does
    /// nothing, and says so, so no click is played for a page that didn't turn.
    @MainActor
    func testAForwardSwipeOnThePresentGoesNowhere() {
        let state = AppState(
            statsStore: StatsStore(persisted: false),
            habitStore: HabitStore(persisted: false),
            sleepStore: SleepStore(persisted: false),
            sessionTypeStore: SessionTypeStore(persisted: false)
        )
        for mode in AppMode.tabs {
            state.mode = mode
            XCTAssertFalse(state.canStepSelectedPeriodForward, "\(mode)")
            XCTAssertFalse(state.stepSelectedPeriod(by: 1), "\(mode)")
        }
        state.mode = .habit
        XCTAssertFalse(state.stepSelectedPeriod(by: -1))
    }
}

import XCTest
@testable import Cadence

/// The widget snapshot is a derived read model, so what these check is that
/// deriving it doesn't quietly lose or distort what the stores actually say.
@MainActor
final class WidgetSnapshotTests: XCTestCase {

    // In-memory throughout: TEST_HOST is Cadence.app, so a persisting store
    // inside a test writes to the real app's data.
    private func makeStores() -> (StatsStore, HabitStore, SleepStore, SessionTypeStore) {
        (StatsStore(persisted: false), HabitStore(persisted: false),
         SleepStore(persisted: false), SessionTypeStore(persisted: false))
    }

    private func build(
        stats: StatsStore, habits: HabitStore, sleep: SleepStore, types: SessionTypeStore,
        active: Session? = nil, suggestion: SessionSuggestion? = nil, now: Date
    ) -> WidgetSnapshot {
        WidgetBridge.snapshot(statsStore: stats, habitStore: habits, sleepStore: sleep,
                              sessionTypeStore: types, active: active,
                              suggestion: suggestion, now: now)
    }

    private func date(_ string: String) -> Date {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        formatter.timeZone = .current
        return formatter.date(from: string)!
    }

    private func entry(_ typeId: String, _ start: Date, _ end: Date) -> SessionEntry {
        SessionEntry(id: UUID(), category: typeId,
                     durationSeconds: end.timeIntervalSince(start),
                     startDate: start, endDate: end)
    }

    // MARK: - Instants, never countdowns

    /// The whole reason a widget clock can tick without the app publishing
    /// every second. If `ActiveBrief` ever grows a `remaining`, this is the
    /// test that should start looking wrong.
    func testActiveSessionTravelsAsInstantsRatherThanARemainingCount() {
        let (stats, habits, sleep, types) = makeStores()
        let start = date("2026-09-16 13:45")
        let session = Session(typeId: "focus", mode: .focus, totalDuration: 50 * 60,
                              startDate: start, targetEndDate: start.addingTimeInterval(50 * 60))

        let snapshot = build(stats: stats, habits: habits, sleep: sleep, types: types,
                             active: session, now: date("2026-09-16 14:11"))

        let active = try? XCTUnwrap(snapshot.active)
        XCTAssertEqual(active?.startDate, start)
        XCTAssertEqual(active?.targetEndDate, start.addingTimeInterval(50 * 60))
        // Derived where it is drawn, from the target — so a snapshot written
        // an hour ago still shows the right number.
        XCTAssertFalse(active?.isOvertime(at: date("2026-09-16 14:11")) ?? true)
        XCTAssertTrue(active?.isOvertime(at: date("2026-09-16 14:40")) ?? false)
    }

    // MARK: - Days

    func testSpansAreMinutesFromTheirOwnMidnight() {
        let (stats, habits, sleep, types) = makeStores()
        var day = DailyStats(date: "2026-09-16")
        day.sessionLog = [entry("focus", date("2026-09-16 09:35"), date("2026-09-16 10:25"))]
        stats.seed(days: [day])

        let snapshot = build(stats: stats, habits: habits, sleep: sleep, types: types,
                             now: date("2026-09-16 14:11"))

        let span = snapshot.day("2026-09-16")?.spans.first
        XCTAssertEqual(span?.span.start, 9 * 60 + 35)
        XCTAssertEqual(span?.span.end, 10 * 60 + 25)
    }

    /// A session filed under the day it started but finishing after midnight
    /// would otherwise wrap round and paint the small hours of its own
    /// morning — an evening block appearing at 00:30.
    func testASessionRunningPastMidnightIsClampedRatherThanWrapped() {
        let (stats, habits, sleep, types) = makeStores()
        var day = DailyStats(date: "2026-09-16")
        day.sessionLog = [entry("focus", date("2026-09-16 23:30"), date("2026-09-17 00:30"))]
        stats.seed(days: [day])

        let snapshot = build(stats: stats, habits: habits, sleep: sleep, types: types,
                             now: date("2026-09-17 14:11"))

        let span = snapshot.day("2026-09-16")?.spans.first
        XCTAssertEqual(span?.span.start, 23 * 60 + 30)
        XCTAssertEqual(span?.span.end, 24 * 60, "the tail should stop at midnight, not restart at it")
    }

    /// Sessions logged before the four-mode redesign carry old ids; the Week
    /// card totals them by type, so they have to land on today's types.
    func testLegacyTypeIdsAreCanonicalisedIntoTodaysTypes() {
        let (stats, habits, sleep, types) = makeStores()
        var day = DailyStats(date: "2026-09-16")
        day.sessionLog = [entry("stretch", date("2026-09-16 10:00"), date("2026-09-16 10:15"))]
        stats.seed(days: [day])

        let snapshot = build(stats: stats, habits: habits, sleep: sleep, types: types,
                             now: date("2026-09-16 14:11"))

        XCTAssertEqual(snapshot.day("2026-09-16")?.minutesByType["move"], 15)
        XCTAssertEqual(snapshot.day("2026-09-16")?.spans.first?.typeId, "move")
    }

    func testNotesCarryNoTimeAndSoDrawNothing() {
        let (stats, habits, sleep, types) = makeStores()
        var day = DailyStats(date: "2026-09-16")
        day.sessionLog = [
            .note(reflection: SessionReflection(notes: "thought"), at: date("2026-09-16 10:30")),
            entry("focus", date("2026-09-16 11:00"), date("2026-09-16 11:50")),
        ]
        stats.seed(days: [day])

        let snapshot = build(stats: stats, habits: habits, sleep: sleep, types: types,
                             now: date("2026-09-16 14:11"))

        XCTAssertEqual(snapshot.day("2026-09-16")?.spans.count, 1)
    }

    // MARK: - The week

    func testWeekRunsMondayToSundayAndKnowsWhichDaysItHasNotReached() {
        let (stats, habits, sleep, types) = makeStores()
        // A Wednesday.
        let snapshot = build(stats: stats, habits: habits, sleep: sleep, types: types,
                             now: date("2026-09-16 14:11"))

        XCTAssertEqual(snapshot.weekStartKey, "2026-09-14")
        XCTAssertEqual(snapshot.weekKeys.first, "2026-09-14")
        XCTAssertEqual(snapshot.weekKeys.last, "2026-09-20")
        XCTAssertEqual(snapshot.weekKeys.count, 7)
        XCTAssertFalse(snapshot.isFuture("2026-09-16"), "today is not the future")
        XCTAssertTrue(snapshot.isFuture("2026-09-17"))
        XCTAssertNil(snapshot.day("2026-09-17"), "a day that hasn't happened has no record")
    }

    func testDaysAreTheFortnightEndingTodayOldestFirst() {
        let (stats, habits, sleep, types) = makeStores()
        let snapshot = build(stats: stats, habits: habits, sleep: sleep, types: types,
                             now: date("2026-09-16 14:11"))

        XCTAssertEqual(snapshot.days.count, 14)
        XCTAssertEqual(snapshot.days.first?.key, "2026-09-03")
        XCTAssertEqual(snapshot.days.last?.key, "2026-09-16")
        XCTAssertEqual(snapshot.todayKey, "2026-09-16")
    }

    // MARK: - Habits

    /// The grace day is the difference between "still open" and "broken". At
    /// 2pm a night-time habit is necessarily unticked, and a widget that read
    /// that as a lapse would be wrong every morning of its life.
    func testAnUntickedTodayKeepsYesterdaysRunRatherThanBreakingIt() {
        let (stats, habits, sleep, types) = makeStores()
        let id = habits.add(name: "Brush teeth")
        for offset in 1...5 {
            let day = Calendar.current.date(byAdding: .day, value: -offset,
                                            to: date("2026-09-16 00:00"))!
            habits.setCompleted(true, habitId: id, on: DayKey.key(for: day))
        }

        let snapshot = build(stats: stats, habits: habits, sleep: sleep, types: types,
                             now: date("2026-09-16 14:11"))

        let habit = snapshot.habits.first { $0.id == id }
        XCTAssertFalse(habit?.keptToday ?? true)
        XCTAssertEqual(habit?.streak, 5, "today hasn't happened yet, so it hasn't been missed")
        XCTAssertTrue(habit?.isAtRisk ?? false)
    }

    func testKeptRunsInTheSameOrderAsTheDays() {
        let (stats, habits, sleep, types) = makeStores()
        let id = habits.add(name: "Water")
        habits.setCompleted(true, habitId: id, on: "2026-09-16")
        habits.setCompleted(true, habitId: id, on: "2026-09-14")

        let snapshot = build(stats: stats, habits: habits, sleep: sleep, types: types,
                             now: date("2026-09-16 14:11"))

        let habit = try? XCTUnwrap(snapshot.habits.first)
        XCTAssertEqual(habit?.kept.count, snapshot.days.count)
        XCTAssertEqual(habit?.kept.last, true, "the last entry is today, by construction")
        let mondayIndex = snapshot.days.firstIndex { $0.key == "2026-09-14" }
        XCTAssertEqual(habit?.kept[mondayIndex ?? 0], true)
        XCTAssertEqual(habit?.kept[(mondayIndex ?? 0) + 1], false)
    }

    /// The trail runs further back than `days`, and still ends on today.
    func testTheTrailReachesPastTheDaysAndEndsOnToday() {
        let (stats, habits, sleep, types) = makeStores()
        let id = habits.add(name: "Water")
        habits.setCompleted(true, habitId: id, on: "2026-09-16")
        habits.setCompleted(true, habitId: id, on: "2026-08-20")   // 27 days back

        let snapshot = build(stats: stats, habits: habits, sleep: sleep, types: types,
                             now: date("2026-09-16 14:11"))

        let trail = snapshot.habits[0].trail
        XCTAssertEqual(trail.count, HabitBrief.trailLength)
        XCTAssertEqual(trail.last, true)
        XCTAssertEqual(trail.first, true, "the oldest cell is four weeks back, less a day")
        XCTAssertEqual(Array(trail.suffix(snapshot.days.count)), snapshot.habits[0].kept)
    }

    // MARK: - Home's cards

    /// Four weeks of nights, ending with the one that ended this morning, and
    /// a missed night kept in its place.
    func testNightsAreFourWeeksEndingThisMorning() {
        let (stats, habits, sleep, types) = makeStores()
        sleep.setEntry(SleepEntry(dateKey: "2026-09-16", bedMinutes: -60, wakeMinutes: 420))
        sleep.setEntry(SleepEntry(dateKey: "2026-08-20", bedMinutes: 0, wakeMinutes: 360))

        let snapshot = build(stats: stats, habits: habits, sleep: sleep, types: types,
                             now: date("2026-09-16 14:11"))

        XCTAssertEqual(snapshot.nights.count, WidgetSnapshot.windowLength)
        XCTAssertEqual(snapshot.nights.last, 480)
        XCTAssertEqual(snapshot.nights.first, 360)
        XCTAssertEqual(snapshot.nights[snapshot.nights.count - 2], nil, "last night but one wasn't logged")
    }

    /// Each day's totals by type, four weeks of them ending today.
    func testDayTotalsAreFourWeeksEndingToday() {
        let (stats, habits, sleep, types) = makeStores()
        var day = DailyStats(date: "2026-09-16")
        day.sessionLog = [entry("focus", date("2026-09-16 09:00"), date("2026-09-16 09:45"))]
        stats.seed(days: [day])

        let snapshot = build(stats: stats, habits: habits, sleep: sleep, types: types,
                             now: date("2026-09-16 14:11"))

        XCTAssertEqual(snapshot.dayTotals.count, WidgetSnapshot.windowLength)
        XCTAssertEqual(snapshot.dayTotals.last, [TypeMinutes(typeId: "focus", minutes: 45)])
        XCTAssertTrue(snapshot.dayTotals.dropLast().allSatisfy(\.isEmpty))
    }

    /// Everything on record runs from the first day anything was logged —
    /// here a night — and adds up every type, biggest first.
    func testAllTimeStartsAtTheFirstThingLogged() {
        let (stats, habits, sleep, types) = makeStores()
        sleep.setEntry(SleepEntry(dateKey: "2026-09-07", bedMinutes: -60, wakeMinutes: 420))
        var day = DailyStats(date: "2026-09-16")
        day.sessionLog = [entry("focus", date("2026-09-16 09:00"), date("2026-09-16 10:30")),
                          entry("move", date("2026-09-16 11:00"), date("2026-09-16 11:15"))]
        stats.seed(days: [day])

        let snapshot = build(stats: stats, habits: habits, sleep: sleep, types: types,
                             now: date("2026-09-16 14:11"))

        XCTAssertEqual(snapshot.allTime.startKey, "2026-09-07")
        XCTAssertEqual(snapshot.allTime.dayCount, 10)
        XCTAssertEqual(snapshot.allTime.totalMinutes, 105)
        XCTAssertEqual(snapshot.allTime.types.map(\.typeId), ["focus", "move"])
    }

    func testTheWeekAHabitReportsLeavesDaysTheWeekHasNotReachedUndecided() {
        let (stats, habits, sleep, types) = makeStores()
        let id = habits.add(name: "Water")
        habits.setCompleted(true, habitId: id, on: "2026-09-14")

        let snapshot = build(stats: stats, habits: habits, sleep: sleep, types: types,
                             now: date("2026-09-16 14:11"))
        let week = snapshot.habits[0].week(in: snapshot)

        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(week[0], true)          // Monday, kept
        XCTAssertEqual(week[1], false)         // Tuesday, missed
        XCTAssertEqual(week[2], false)         // today, not yet
        XCTAssertNil(week[3], "Thursday hasn't happened, which is not the same as missed")
    }

    // MARK: - The widget's own ticks, laid over the app's snapshot

    func testATickMadeInTheWidgetShowsBeforeTheAppHasSeenIt() {
        let (stats, habits, sleep, types) = makeStores()
        let id = habits.add(name: "Brush teeth")
        for offset in 1...3 {
            let day = Calendar.current.date(byAdding: .day, value: -offset,
                                            to: date("2026-09-16 00:00"))!
            habits.setCompleted(true, habitId: id, on: DayKey.key(for: day))
        }
        let snapshot = build(stats: stats, habits: habits, sleep: sleep, types: types,
                             now: date("2026-09-16 14:11"))
        XCTAssertEqual(snapshot.habits[0].streak, 3)

        let ticked = snapshot.applying([
            WidgetCommand(habitId: id, dateKey: "2026-09-16", completed: true)
        ])

        XCTAssertTrue(ticked.habits[0].keptToday)
        XCTAssertEqual(ticked.habits[0].trail.last, true, "the trail's today is the same today")
        XCTAssertEqual(ticked.habits[0].streak, 4, "ticking today extends the run it was holding")
        XCTAssertEqual(ticked.habitsKeptToday, 1)
    }

    func testUntickingInTheWidgetTakesTheDayBackOffTheRun() {
        let (stats, habits, sleep, types) = makeStores()
        let id = habits.add(name: "Water")
        for offset in 0...3 {
            let day = Calendar.current.date(byAdding: .day, value: -offset,
                                            to: date("2026-09-16 00:00"))!
            habits.setCompleted(true, habitId: id, on: DayKey.key(for: day))
        }
        let snapshot = build(stats: stats, habits: habits, sleep: sleep, types: types,
                             now: date("2026-09-16 14:11"))
        XCTAssertEqual(snapshot.habits[0].streak, 4)

        let cleared = snapshot.applying([
            WidgetCommand(habitId: id, dateKey: "2026-09-16", completed: false)
        ])

        XCTAssertFalse(cleared.habits[0].keptToday)
        XCTAssertEqual(cleared.habits[0].streak, 3)
    }

    /// A command for a habit that has since been deleted, or a day that has
    /// scrolled out of the fortnight, must not take anything else with it.
    func testACommandThatMatchesNothingIsIgnoredRatherThanApplied() {
        let (stats, habits, sleep, types) = makeStores()
        let id = habits.add(name: "Water")
        let snapshot = build(stats: stats, habits: habits, sleep: sleep, types: types,
                             now: date("2026-09-16 14:11"))

        let unchanged = snapshot.applying([
            WidgetCommand(habitId: "deleted-habit", dateKey: "2026-09-16", completed: true),
            WidgetCommand(habitId: id, dateKey: "2020-01-01", completed: true),
        ])

        XCTAssertEqual(unchanged, snapshot)
    }

    func testApplyingTheSameTickTwiceOnlyCountsOnce() {
        let (stats, habits, sleep, types) = makeStores()
        let id = habits.add(name: "Water")
        let snapshot = build(stats: stats, habits: habits, sleep: sleep, types: types,
                             now: date("2026-09-16 14:11"))

        let once = snapshot.applying([WidgetCommand(habitId: id, dateKey: "2026-09-16", completed: true)])
        let twice = snapshot.applying([
            WidgetCommand(habitId: id, dateKey: "2026-09-16", completed: true),
            WidgetCommand(habitId: id, dateKey: "2026-09-16", completed: true),
        ])

        XCTAssertEqual(once.habits[0].streak, twice.habits[0].streak)
    }

    // MARK: - Round trip

    func testTheSnapshotSurvivesEncodingUnchanged() throws {
        let (stats, habits, sleep, types) = makeStores()
        _ = habits.add(name: "Water")
        var day = DailyStats(date: "2026-09-16")
        day.sessionLog = [entry("focus", date("2026-09-16 09:00"), date("2026-09-16 09:50"))]
        stats.seed(days: [day])
        let start = date("2026-09-16 13:45")
        let snapshot = build(
            stats: stats, habits: habits, sleep: sleep, types: types,
            active: Session(typeId: "focus", mode: .focus, totalDuration: 3000,
                            startDate: start, targetEndDate: start.addingTimeInterval(3000)),
            now: date("2026-09-16 14:11"))

        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: data)

        XCTAssertEqual(decoded, snapshot)
    }
}

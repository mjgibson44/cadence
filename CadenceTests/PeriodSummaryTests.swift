import XCTest
@testable import Cadence

/// The summary pages' arithmetic: which days a window contains, and what one
/// window adds up to.
final class PeriodSummaryTests: XCTestCase {

    /// Wednesday 2 Sep 2026. Every window ends here.
    private let today = DayRows.date(for: "2026-09-02")!

    private func day(_ key: String) -> Date { DayRows.date(for: key)! }

    // MARK: - Rolling windows

    /// Ten days means today and the nine behind it, today included.
    func testTrailingWindowEndsToday() {
        let row = TrailingRows.row(days: 10, today: today)
        XCTAssertEqual(row.key, "2026-08-24")
        XCTAssertEqual(row.days.count, 10)
        XCTAssertEqual(row.days.first?.key, "2026-08-24")
        XCTAssertEqual(row.days.last?.key, "2026-09-02")
        XCTAssertEqual(row.end, today)
        XCTAssertEqual(row.days.filter(\.isToday).map(\.key), ["2026-09-02"])
        // A window that runs up to now is always the one being lived.
        XCTAssertTrue(row.isCurrent)
    }

    func testThirtyDayWindowCrossesTheMonthBoundary() {
        let row = TrailingRows.row(days: 30, today: today)
        XCTAssertEqual(row.key, "2026-08-04")
        XCTAssertEqual(row.days.count, 30)
        XCTAssertEqual(row.end, today)
        // Only the Mondays break the run of day rows into weeks.
        XCTAssertEqual(row.days.filter(\.startsWeek).map(\.key),
                       ["2026-08-10", "2026-08-17", "2026-08-24", "2026-08-31"])
    }

    // MARK: - The Summary page's stretches

    /// A week runs Monday to Sunday, the days still to come included, and a
    /// step back is the whole week before.
    func testSummaryWeekRunsMondayToSundayAndStepsBack() {
        let week = SummaryRange.week.period(offset: 0, today: today)
        XCTAssertEqual(week.days.map(\.key).first, "2026-08-31")
        XCTAssertEqual(week.days.map(\.key).last, "2026-09-06")
        XCTAssertTrue(week.isCurrent)
        let before = SummaryRange.week.period(offset: -1, today: today)
        XCTAssertEqual(before.days.first?.key, "2026-08-24")
        XCTAssertEqual(before.days.count, 7)
        XCTAssertFalse(before.isCurrent)
    }

    func testSummaryMonthAndYearCoverTheWholeCalendarStretch() {
        let month = SummaryRange.month.period(offset: -1, today: today)
        XCTAssertEqual(month.days.first?.key, "2026-08-01")
        XCTAssertEqual(month.days.count, 31)
        let year = SummaryRange.year.period(offset: 0, today: today)
        XCTAssertEqual(year.days.first?.key, "2026-01-01")
        XCTAssertEqual(year.days.last?.key, "2026-12-31")
        XCTAssertEqual(year.label, "2026")
    }

    /// The figures stop at today; a stretch already over is left whole.
    func testSummaryElapsedStopsAtToday() {
        let week = SummaryRange.week.period(offset: 0, today: today)
        let soFar = SummaryRange.elapsed(week, today: today)
        XCTAssertEqual(soFar.days.map(\.key), ["2026-08-31", "2026-09-01", "2026-09-02"])
        XCTAssertEqual(soFar.label, week.label)
        let before = SummaryRange.week.period(offset: -1, today: today)
        XCTAssertEqual(SummaryRange.elapsed(before, today: today), before)
    }

    func testWindowLabelNamesBothEnds() {
        XCTAssertEqual(TrailingRows.row(days: 10, today: today).label, "Aug 24 – Sep 2")
    }

    /// Reaching back into another year has to say which, or "Dec 3" reads as
    /// a date that hasn't happened.
    func testWindowLabelStatesTheYearOnlyWhenItChanges() {
        XCTAssertEqual(
            PeriodRows.rangeLabel(from: day("2025-12-03"), to: today, today: today),
            "Dec 3, 2025 – Sep 2"
        )
    }

    // MARK: - All time

    func testAllTimeRunsFromTheFirstDayRecorded() {
        let row = AllTimeRows.row(from: day("2026-08-30"), today: today)
        XCTAssertEqual(row.key, "2026-08-30")
        XCTAssertEqual(row.days.count, 4)
        XCTAssertEqual(row.end, today)
        XCTAssertEqual(row.label, "Aug 30 – Sep 2")
        XCTAssertTrue(row.isCurrent)
    }

    /// A fresh install has nothing behind it; the page reads as today rather
    /// than as an empty card.
    func testAllTimeWithNothingRecordedIsJustToday() {
        let row = AllTimeRows.row(from: nil, today: today)
        XCTAssertEqual(row.days.map(\.key), ["2026-09-02"])
        XCTAssertEqual(row.label, "Sep 2")
    }

    /// A clock that has gone backwards, or a day key from the future, must not
    /// produce a window running the wrong way.
    func testAllTimeNeverStartsAfterToday() {
        let row = AllTimeRows.row(from: day("2026-12-25"), today: today)
        XCTAssertEqual(row.days.map(\.key), ["2026-09-02"])
    }

    // MARK: - Stats

    /// A window of `days` days beginning on `key`. `PeriodSummary.stats`
    /// doesn't care how a window was chosen, only which days it holds and
    /// whether it runs up to today.
    private func window(from key: String, days: Int = 7) -> PeriodRow {
        let start = day(key)
        let end = Calendar.current.date(byAdding: .day, value: days - 1, to: start)!
        return PeriodRows.row(start: start, dayCount: days,
                              label: PeriodRows.rangeLabel(from: start, to: end, today: today),
                              isCurrent: start <= today && today <= end,
                              today: today)
    }

    private func stores(sleepDays: [String] = [], habitNames: [String] = [],
                        completions: [String: [String]] = [:])
    -> (habits: HabitStore, sleep: SleepStore) {
        let habits = HabitStore(persisted: false)
        for name in habitNames { habits.add(name: name) }
        for (dayKey, names) in completions {
            for name in names {
                guard let habit = habits.habits.first(where: { $0.name == name }) else { continue }
                habits.setCompleted(true, habitId: habit.id, on: dayKey)
            }
        }
        let sleep = SleepStore(persisted: false)
        for dayKey in sleepDays {
            // 10:30pm → 7:00am: eight and a half hours.
            sleep.setEntry(SleepEntry(dateKey: dayKey, bedMinutes: -90, wakeMinutes: 420))
        }
        return (habits, sleep)
    }

    /// The average divides by the nights actually recorded, not by the days in
    /// the window — two logged nights average those two.
    func testSleepAveragesOverTheNightsRecorded() {
        let (habits, sleep) = stores(sleepDays: ["2026-08-25", "2026-08-27"])
        let stats = PeriodSummary.stats(period: window(from: "2026-08-24"), habitStore: habits,
                                      sleepStore: sleep, today: today)
        XCTAssertEqual(stats.totalSleepMinutes, 2 * 510)
        XCTAssertEqual(stats.sleepNights, 2)
        XCTAssertEqual(stats.averageSleepMinutes, 510)
    }

    func testSleepAverageIsNilWithoutData() {
        let (habits, sleep) = stores()
        let stats = PeriodSummary.stats(period: window(from: "2026-08-24"), habitStore: habits,
                                      sleepStore: sleep, today: today)
        XCTAssertEqual(stats.totalSleepMinutes, 0)
        XCTAssertNil(stats.averageSleepMinutes)
    }

    func testHabitsCountAgainstEveryDayOfAClosedWindow() {
        let allDays = ["2026-08-24", "2026-08-25", "2026-08-26", "2026-08-27",
                       "2026-08-28", "2026-08-29", "2026-08-30"]
        var completions: [String: [String]] = [:]
        for dayKey in allDays { completions[dayKey] = ["Steps"] }
        // Read on four of the seven days.
        for dayKey in allDays.prefix(4) { completions[dayKey]?.append("Read") }

        let (habits, sleep) = stores(habitNames: ["Steps", "Read"], completions: completions)
        let stats = PeriodSummary.stats(period: window(from: "2026-08-24"), habitStore: habits,
                                      sleepStore: sleep, today: today)
        XCTAssertEqual(stats.daysElapsed, 7)
        XCTAssertEqual(stats.habitsCompleted, 11)
        XCTAssertEqual(stats.habitsPossible, 14)
        XCTAssertEqual(PeriodSummary.averageLabel(stats.averageHabits), "1.6")
        XCTAssertTrue(stats.isComplete)

        // Each habit reports its own window: seven days out of seven for the
        // one kept every day, four for the other.
        let steps = habits.habits.first { $0.name == "Steps" }!
        let read = habits.habits.first { $0.name == "Read" }!
        XCTAssertEqual(stats.habits.map(\.id), [steps.id, read.id])
        XCTAssertEqual(stats.habits.map(\.completed), [7, 4])
        XCTAssertEqual(stats.habits.map(\.isSuper), [true, false])
        // Only the habit kept every day is a super habit.
        XCTAssertEqual(stats.superHabitIds, [steps.id])
    }

    /// The streak beside a habit is read at the end of the window being shown,
    /// not today — one that closed a month ago reports what it stood at then.
    func testStreaksAreReadAtTheEndOfTheWindowShown() {
        let (habits, sleep) = stores(habitNames: ["Steps"],
                                     completions: ["2026-08-28": ["Steps"],
                                                   "2026-08-29": ["Steps"],
                                                   "2026-08-30": ["Steps"],
                                                   // Kept since, which the
                                                   // finished week can't know.
                                                   "2026-08-31": ["Steps"],
                                                   "2026-09-01": ["Steps"]])
        let stats = PeriodSummary.stats(period: window(from: "2026-08-24"), habitStore: habits,
                                      sleepStore: sleep, today: today)
        XCTAssertEqual(stats.habits.map(\.streak), [3])
    }

    /// A closed window is closed: a habit dropped on its last day reports zero,
    /// not the run that ended the day before. (Today gets that grace, because
    /// today isn't over.)
    func testAClosedWindowReportsAStreakItsLastDayBroke() {
        let (habits, sleep) = stores(habitNames: ["Steps"],
                                     completions: ["2026-08-26": ["Steps"],
                                                   "2026-08-27": ["Steps"],
                                                   "2026-08-28": ["Steps"],
                                                   "2026-08-29": ["Steps"]])
        let stats = PeriodSummary.stats(period: window(from: "2026-08-24"), habitStore: habits,
                                      sleepStore: sleep, today: today)
        XCTAssertEqual(stats.habits.map(\.streak), [0])
        XCTAssertEqual(stats.habits.map(\.completed), [4])
    }

    /// A live window's streaks are read as of today — with today's grace day, so
    /// a run carried in from before it still shows before today is ticked.
    func testCurrentWindowStreakKeepsTodaysGraceDay() {
        let (habits, sleep) = stores(habitNames: ["Steps"],
                                     completions: ["2026-08-29": ["Steps"],
                                                   "2026-08-30": ["Steps"],
                                                   "2026-08-31": ["Steps"],
                                                   "2026-09-01": ["Steps"]])
        // Today (Sep 2) isn't ticked yet; the four days behind it still count.
        let stats = PeriodSummary.stats(period: window(from: "2026-08-31"), habitStore: habits,
                                      sleepStore: sleep, today: today)
        XCTAssertEqual(stats.habits.map(\.streak), [4])
    }

    /// A live window's streaks are read as of today: counting back from its last
    /// day, which hasn't happened, would report zero for everything.
    func testCurrentWindowStreaksAreReadAsOfToday() {
        let (habits, sleep) = stores(habitNames: ["Steps"],
                                     completions: ["2026-08-31": ["Steps"],
                                                   "2026-09-01": ["Steps"],
                                                   "2026-09-02": ["Steps"]])
        let stats = PeriodSummary.stats(period: window(from: "2026-08-31"), habitStore: habits,
                                      sleepStore: sleep, today: today)
        XCTAssertEqual(stats.habits.map(\.streak), [3])
        XCTAssertEqual(stats.habits.map(\.completed), [3])
    }

    /// A live window counts only the days that have happened, and can't have
    /// super habits yet — the days left in it haven't been kept.
    func testCurrentWindowCountsOnlyElapsedDays() {
        let elapsed = ["2026-08-31", "2026-09-01", "2026-09-02"]
        var completions: [String: [String]] = [:]
        for dayKey in elapsed { completions[dayKey] = ["Steps"] }

        let (habits, sleep) = stores(habitNames: ["Steps", "Read"], completions: completions)
        let stats = PeriodSummary.stats(period: window(from: "2026-08-31"), habitStore: habits,
                                      sleepStore: sleep, today: today)
        XCTAssertFalse(stats.isComplete)
        XCTAssertEqual(stats.daysElapsed, 3)
        XCTAssertEqual(stats.habitsCompleted, 3)
        XCTAssertEqual(stats.habitsPossible, 6)
        XCTAssertEqual(PeriodSummary.averageLabel(stats.averageHabits), "1")
        // The days left in the window can't have been kept, so nothing is
        // "super" yet — but each habit still reports its days so far.
        XCTAssertTrue(stats.superHabitIds.isEmpty)
        XCTAssertEqual(stats.habits.map(\.completed), [3, 0])
    }

    /// A disabled habit is neither counted nor eligible to be a super habit.
    func testDisabledHabitsAreLeftOut() {
        let allDays = ["2026-08-24", "2026-08-25", "2026-08-26", "2026-08-27",
                       "2026-08-28", "2026-08-29", "2026-08-30"]
        var completions: [String: [String]] = [:]
        for dayKey in allDays { completions[dayKey] = ["Steps", "Read"] }

        let (habits, sleep) = stores(habitNames: ["Steps", "Read"], completions: completions)
        var read = habits.habits.first { $0.name == "Read" }!
        read.enabled = false
        habits.update(read)

        let stats = PeriodSummary.stats(period: window(from: "2026-08-24"), habitStore: habits,
                                      sleepStore: sleep, today: today)
        XCTAssertEqual(stats.habitCount, 1)
        XCTAssertEqual(stats.habitsCompleted, 7)
        XCTAssertEqual(stats.habitsPossible, 7)
        XCTAssertEqual(stats.habits.count, 1)
        XCTAssertEqual(stats.superHabitIds.count, 1)
    }

    // MARK: - What the All card reports per habit

    /// The All page has no room to draw a cell per day, so each habit is three
    /// figures: the share of the stretch it was kept, the run it stands at,
    /// and the best run inside it.
    func testHabitReportsItsShareOfTheWindow() {
        let (habits, sleep) = stores(habitNames: ["Steps"],
                                     completions: ["2026-08-27": ["Steps"],
                                                   "2026-08-28": ["Steps"],
                                                   "2026-08-30": ["Steps"]])
        // Aug 24-30: three of the seven days.
        let stats = PeriodSummary.stats(period: window(from: "2026-08-24"), habitStore: habits,
                                        sleepStore: sleep, today: today)
        let steps = try! XCTUnwrap(stats.habits.first)
        XCTAssertEqual(steps.completed, 3)
        XCTAssertEqual(steps.percentKept, 43)   // 3/7, rounded
        XCTAssertEqual(steps.longest, 2)        // Aug 27-28
        XCTAssertEqual(steps.streak, 1)         // Aug 30 kept, Aug 29 not
    }

    /// Kept every day is 100%; never kept is 0, not a divide by zero.
    func testShareOfTheWindowCoversBothEnds() {
        let allDays = ["2026-08-24", "2026-08-25", "2026-08-26", "2026-08-27",
                       "2026-08-28", "2026-08-29", "2026-08-30"]
        var completions: [String: [String]] = [:]
        for dayKey in allDays { completions[dayKey] = ["Steps"] }

        let (habits, sleep) = stores(habitNames: ["Steps", "Read"], completions: completions)
        let stats = PeriodSummary.stats(period: window(from: "2026-08-24"), habitStore: habits,
                                        sleepStore: sleep, today: today)
        XCTAssertEqual(stats.habits.map(\.percentKept), [100, 0])
        XCTAssertEqual(PeriodHabitStat(id: "x", days: [], streak: 0).percentKept, 0)
    }

    func testAverageLabelDropsAWholeNumbersDecimal() {
        XCTAssertEqual(PeriodSummary.averageLabel(8), "8")
        XCTAssertEqual(PeriodSummary.averageLabel(7.5), "7.5")
        XCTAssertEqual(PeriodSummary.averageLabel(0), "0")
    }
}

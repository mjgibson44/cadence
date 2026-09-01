import XCTest
@testable import Cadence

/// The Week and Month pages' arithmetic: which days a period contains, and
/// what one period adds up to.
final class PeriodSummaryTests: XCTestCase {

    /// Wednesday of the week beginning Mon 31 Aug 2026 — so Aug 24-30 is a
    /// finished week and Aug 31-Sep 6 is the one being lived.
    private let today = DayRows.date(for: "2026-09-02")!

    private func day(_ key: String) -> Date { DayRows.date(for: key)! }

    // MARK: - Weeks

    func testWeekStartsOnMonday() {
        for key in ["2026-08-31", "2026-09-01", "2026-09-05", "2026-09-06"] {
            XCTAssertEqual(WeekRows.start(ofWeekContaining: day(key)), day("2026-08-31"),
                           "\(key) belongs to the week beginning Aug 31")
        }
        // Sunday closes its week rather than opening the next one.
        XCTAssertEqual(WeekRows.start(ofWeekContaining: day("2026-08-30")), day("2026-08-24"))
    }

    /// A week carries all seven of its days, including the ones the week being
    /// lived hasn't reached yet.
    func testRowCarriesItsSevenDays() {
        let row = WeekRows.row(containing: day("2026-09-02"), today: today)
        XCTAssertEqual(row.key, "2026-08-31")
        XCTAssertEqual(row.days.map(\.key),
                       ["2026-08-31", "2026-09-01", "2026-09-02", "2026-09-03",
                        "2026-09-04", "2026-09-05", "2026-09-06"])
        XCTAssertEqual(row.days.filter(\.isToday).map(\.key), ["2026-09-02"])
        XCTAssertEqual(row.end, day("2026-09-06"))
        XCTAssertTrue(row.isCurrent)
    }

    /// Only the week being lived is current; the ones behind it are closed.
    func testPastWeekIsNotCurrent() {
        let row = WeekRows.row(containing: day("2026-08-26"), today: today)
        XCTAssertEqual(row.key, "2026-08-24")
        XCTAssertFalse(row.isCurrent)
    }

    func testLabelRepeatsTheMonthOnlyWhenItChanges() {
        XCTAssertEqual(WeekRows.label(start: day("2026-08-24")), "Aug 24-30")
        XCTAssertEqual(WeekRows.label(start: day("2026-08-31")), "Aug 31-Sep 6")
    }

    // MARK: - Months

    /// A month carries every one of its days, from the first to the last.
    func testMonthRowCoversTheWholeMonth() {
        let row = MonthRows.row(containing: day("2026-09-17"), today: today)
        XCTAssertEqual(row.key, "2026-09-01")
        XCTAssertEqual(row.days.count, 30)
        XCTAssertEqual(row.end, day("2026-09-30"))
        XCTAssertEqual(row.label, "September 2026")
        XCTAssertTrue(row.isCurrent)
        // Only the Mondays break the run of day rows into weeks.
        XCTAssertEqual(row.days.filter(\.startsWeek).map(\.dayNumber), [7, 14, 21, 28])
    }

    /// February's short month, and a month behind the one being lived.
    func testPastMonthIsNotCurrent() {
        let row = MonthRows.row(containing: day("2026-02-10"), today: today)
        XCTAssertEqual(row.key, "2026-02-01")
        XCTAssertEqual(row.days.count, 28)
        XCTAssertFalse(row.isCurrent)
    }

    /// The month being lived counts habits against the days that have
    /// happened, not against all thirty — the same rule the week follows.
    func testMonthCountsOnlyElapsedDays() {
        let (habits, sleep) = stores(habitNames: ["Steps", "Read"],
                                     completions: ["2026-09-01": ["Steps", "Read"],
                                                   "2026-09-02": ["Steps"]])
        let stats = PeriodSummary.stats(period: MonthRows.row(containing: day("2026-09-10"),
                                                              today: today),
                                        habitStore: habits, sleepStore: sleep, today: today)
        XCTAssertEqual(stats.daysElapsed, 2)      // Sep 1 and 2
        XCTAssertEqual(stats.habitsCompleted, 3)
        XCTAssertEqual(stats.habitsPossible, 4)
        XCTAssertEqual(stats.habits.map(\.days.count), [30, 30])
        XCTAssertFalse(stats.isComplete)
        // Nothing is kept every day of a month barely begun.
        XCTAssertTrue(stats.superHabitIds.isEmpty)
    }

    // MARK: - Stats

    private func week(_ key: String) -> PeriodRow {
        WeekRows.row(containing: day(key), today: today)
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

    /// The average divides by the nights actually recorded, not by seven — two
    /// logged nights average those two.
    func testSleepAveragesOverTheNightsRecorded() {
        let (habits, sleep) = stores(sleepDays: ["2026-08-25", "2026-08-27"])
        let stats = PeriodSummary.stats(period: week("2026-08-24"), habitStore: habits,
                                      sleepStore: sleep, today: today)
        XCTAssertEqual(stats.totalSleepMinutes, 2 * 510)
        XCTAssertEqual(stats.sleepNights, 2)
        XCTAssertEqual(stats.averageSleepMinutes, 510)
    }

    func testSleepAverageIsNilWithoutData() {
        let (habits, sleep) = stores()
        let stats = PeriodSummary.stats(period: week("2026-08-24"), habitStore: habits,
                                      sleepStore: sleep, today: today)
        XCTAssertEqual(stats.totalSleepMinutes, 0)
        XCTAssertNil(stats.averageSleepMinutes)
    }

    func testHabitsCountAgainstEveryDayOfAFinishedWeek() {
        let allWeek = ["2026-08-24", "2026-08-25", "2026-08-26", "2026-08-27",
                       "2026-08-28", "2026-08-29", "2026-08-30"]
        var completions: [String: [String]] = [:]
        for dayKey in allWeek { completions[dayKey] = ["Steps"] }
        // Read on four of the seven days.
        for dayKey in allWeek.prefix(4) { completions[dayKey]?.append("Read") }

        let (habits, sleep) = stores(habitNames: ["Steps", "Read"], completions: completions)
        let stats = PeriodSummary.stats(period: week("2026-08-24"), habitStore: habits,
                                      sleepStore: sleep, today: today)
        XCTAssertEqual(stats.daysElapsed, 7)
        XCTAssertEqual(stats.habitsCompleted, 11)
        XCTAssertEqual(stats.habitsPossible, 14)
        XCTAssertEqual(PeriodSummary.averageLabel(stats.averageHabits), "1.6")
        XCTAssertTrue(stats.isComplete)

        // Each habit reports its own week: seven days out of seven for the
        // one kept every day, four for the other.
        let steps = habits.habits.first { $0.name == "Steps" }!
        let read = habits.habits.first { $0.name == "Read" }!
        XCTAssertEqual(stats.habits.map(\.id), [steps.id, read.id])
        XCTAssertEqual(stats.habits.map(\.completed), [7, 4])
        XCTAssertEqual(stats.habits.map(\.isSuper), [true, false])
        // Only the habit kept every day is a super habit.
        XCTAssertEqual(stats.superHabitIds, [steps.id])
    }

    /// The streak beside a habit is read at the end of the week being shown,
    /// not today — a week from a month ago reports what it stood at then.
    func testStreaksAreReadAtTheEndOfTheWeekShown() {
        let (habits, sleep) = stores(habitNames: ["Steps"],
                                     completions: ["2026-08-28": ["Steps"],
                                                   "2026-08-29": ["Steps"],
                                                   "2026-08-30": ["Steps"],
                                                   // Kept since, which the
                                                   // finished week can't know.
                                                   "2026-08-31": ["Steps"],
                                                   "2026-09-01": ["Steps"]])
        let stats = PeriodSummary.stats(period: week("2026-08-24"), habitStore: habits,
                                      sleepStore: sleep, today: today)
        XCTAssertEqual(stats.habits.map(\.streak), [3])
    }

    /// A finished week is finished: a habit dropped on its Sunday reports
    /// zero, not the run that ended on the Saturday. (Today gets that grace,
    /// because today isn't over.)
    func testAFinishedWeekReportsAStreakItsLastDayBroke() {
        let (habits, sleep) = stores(habitNames: ["Steps"],
                                     completions: ["2026-08-26": ["Steps"],
                                                   "2026-08-27": ["Steps"],
                                                   "2026-08-28": ["Steps"],
                                                   "2026-08-29": ["Steps"]])
        let stats = PeriodSummary.stats(period: week("2026-08-24"), habitStore: habits,
                                      sleepStore: sleep, today: today)
        XCTAssertEqual(stats.habits.map(\.streak), [0])
        XCTAssertEqual(stats.habits.map(\.completed), [4])
    }

    /// This week's streaks are read as of today — with today's grace day, so
    /// a run carried out of last week still shows before today is ticked.
    func testCurrentWeekStreakKeepsTodaysGraceDay() {
        let (habits, sleep) = stores(habitNames: ["Steps"],
                                     completions: ["2026-08-29": ["Steps"],
                                                   "2026-08-30": ["Steps"],
                                                   "2026-08-31": ["Steps"],
                                                   "2026-09-01": ["Steps"]])
        // Today (Sep 2) isn't ticked yet; the four days behind it still count.
        let stats = PeriodSummary.stats(period: week("2026-08-31"), habitStore: habits,
                                      sleepStore: sleep, today: today)
        XCTAssertEqual(stats.habits.map(\.streak), [4])
    }

    /// This week's streaks are read as of today: counting back from a Sunday
    /// that hasn't happened would report zero for everything.
    func testCurrentWeekStreaksAreReadAsOfToday() {
        let (habits, sleep) = stores(habitNames: ["Steps"],
                                     completions: ["2026-08-31": ["Steps"],
                                                   "2026-09-01": ["Steps"],
                                                   "2026-09-02": ["Steps"]])
        let stats = PeriodSummary.stats(period: week("2026-08-31"), habitStore: habits,
                                      sleepStore: sleep, today: today)
        XCTAssertEqual(stats.habits.map(\.streak), [3])
        XCTAssertEqual(stats.habits.map(\.completed), [3])
    }

    /// The week in progress counts only the days that have happened, and can't
    /// have super habits yet — the days left in it haven't been kept.
    func testCurrentWeekCountsOnlyElapsedDays() {
        let elapsed = ["2026-08-31", "2026-09-01", "2026-09-02"]
        var completions: [String: [String]] = [:]
        for dayKey in elapsed { completions[dayKey] = ["Steps"] }

        let (habits, sleep) = stores(habitNames: ["Steps", "Read"], completions: completions)
        let stats = PeriodSummary.stats(period: week("2026-08-31"), habitStore: habits,
                                      sleepStore: sleep, today: today)
        XCTAssertFalse(stats.isComplete)
        XCTAssertEqual(stats.daysElapsed, 3)
        XCTAssertEqual(stats.habitsCompleted, 3)
        XCTAssertEqual(stats.habitsPossible, 6)
        XCTAssertEqual(PeriodSummary.averageLabel(stats.averageHabits), "1")
        // The days left in the week can't have been kept, so nothing is
        // "super" yet — but each habit still reports its days so far.
        XCTAssertTrue(stats.superHabitIds.isEmpty)
        XCTAssertEqual(stats.habits.map(\.completed), [3, 0])
    }

    /// A disabled habit is neither counted nor eligible to be a super habit.
    func testDisabledHabitsAreLeftOut() {
        let allWeek = ["2026-08-24", "2026-08-25", "2026-08-26", "2026-08-27",
                       "2026-08-28", "2026-08-29", "2026-08-30"]
        var completions: [String: [String]] = [:]
        for dayKey in allWeek { completions[dayKey] = ["Steps", "Read"] }

        let (habits, sleep) = stores(habitNames: ["Steps", "Read"], completions: completions)
        var read = habits.habits.first { $0.name == "Read" }!
        read.enabled = false
        habits.update(read)

        let stats = PeriodSummary.stats(period: week("2026-08-24"), habitStore: habits,
                                      sleepStore: sleep, today: today)
        XCTAssertEqual(stats.habitCount, 1)
        XCTAssertEqual(stats.habitsCompleted, 7)
        XCTAssertEqual(stats.habitsPossible, 7)
        XCTAssertEqual(stats.habits.count, 1)
        XCTAssertEqual(stats.superHabitIds.count, 1)
    }

    // MARK: - What the week was said to be

    /// One day's stats holding a session with a reflection, and optionally a
    /// meal, so the mention counting has something to read.
    private func statsDay(_ dayKey: String, feelings: [String] = [], health: [String] = [],
                          mood: SessionMood? = nil, food: FoodLog? = nil) -> DailyStats {
        var stats = DailyStats(date: dayKey)
        let start = day(dayKey).addingTimeInterval(9 * 3600)
        var entry = SessionEntry(id: UUID(), category: "focus", durationSeconds: 3600,
                                 startDate: start, endDate: start.addingTimeInterval(3600))
        entry.reflection = SessionReflection(mood: mood, feelings: feelings, health: health,
                                             notes: "A note that is not a word to count.")
        stats.sessionLog = [entry]
        if let food {
            stats.sessionLog.append(SessionEntry.note(
                reflection: SessionReflection(food: food),
                at: start.addingTimeInterval(4 * 3600)
            ))
        }
        return stats
    }

    func testMentionsCountEveryWordTheWeekWasGiven() {
        let statsByDay = [
            "2026-08-24": statsDay("2026-08-24", feelings: ["Tired", "Stuck"], mood: .low),
            "2026-08-25": statsDay("2026-08-25", feelings: ["Tired"], health: ["Headache"],
                                   food: FoodLog(ingredients: ["Rice"], after: ["Headache"])),
            "2026-08-26": statsDay("2026-08-26", feelings: ["Tired"]),
        ]
        let (_, sleep) = stores()
        sleep.setEntry(SleepEntry(dateKey: "2026-08-25", bedMinutes: -90, wakeMinutes: 420,
                                  symptoms: ["Restless"]))

        let mentions = PeriodSummary.mentions(period: week("2026-08-24"), statsByDay: statsByDay,
                                            sleepStore: sleep)
        XCTAssertEqual(mentions.hidden, 0)
        let byWord = Dictionary(uniqueKeysWithValues: mentions.chips.map { ($0.word, $0) })
        XCTAssertEqual(byWord["Tired"]?.count, 3)
        XCTAssertEqual(byWord["Tired"]?.kind, .feeling)
        // Said once as a session symptom and once after a meal.
        XCTAssertEqual(byWord["Headache"]?.count, 2)
        XCTAssertEqual(byWord["Headache"]?.kind, .health)
        XCTAssertEqual(byWord["Rice"]?.kind, .food)
        XCTAssertEqual(byWord["Restless"]?.kind, .sleep)
        XCTAssertEqual(byWord["Low"]?.kind, .mood)
        // Most-said first; the note's sentence is not a word to count.
        XCTAssertEqual(mentions.chips.first?.word, "Tired")
        XCTAssertNil(mentions.chips.first { $0.word.contains("note") })
    }

    /// Days outside the week aren't the week's to count.
    func testMentionsIgnoreDaysOutsideTheWeek() {
        let statsByDay = [
            "2026-08-23": statsDay("2026-08-23", feelings: ["Tired"]),
            "2026-08-24": statsDay("2026-08-24", feelings: ["Tired"]),
            "2026-08-31": statsDay("2026-08-31", feelings: ["Tired"]),
        ]
        let (_, sleep) = stores()
        let mentions = PeriodSummary.mentions(period: week("2026-08-24"), statsByDay: statsByDay,
                                            sleepStore: sleep)
        XCTAssertEqual(mentions.chips.map(\.count), [1])
    }

    /// Case and stray spacing don't make a second word of the same word; the
    /// spelling it was first written with is the one shown.
    func testMentionsMatchWordsRegardlessOfCase() {
        let statsByDay = [
            "2026-08-24": statsDay("2026-08-24", feelings: ["Tired", " tired "]),
            "2026-08-25": statsDay("2026-08-25", feelings: ["TIRED"]),
        ]
        let (_, sleep) = stores()
        let mentions = PeriodSummary.mentions(period: week("2026-08-24"), statsByDay: statsByDay,
                                            sleepStore: sleep)
        XCTAssertEqual(mentions.chips.count, 1)
        XCTAssertEqual(mentions.chips.first?.word, "Tired")
        XCTAssertEqual(mentions.chips.first?.count, 3)
    }

    /// The rarest words are crowded off the end rather than making the card
    /// endless — and the number left off is reported, not swallowed.
    func testMentionsReportWhatDidNotFit() {
        let many = (1...10).map { "Word\($0)" }
        let statsByDay = [
            "2026-08-24": statsDay("2026-08-24", feelings: many),
            "2026-08-25": statsDay("2026-08-25", feelings: ["Tired", "Tired"]),
        ]
        let (_, sleep) = stores()
        let mentions = PeriodSummary.mentions(period: week("2026-08-24"), statsByDay: statsByDay,
                                            sleepStore: sleep, limit: 4)
        XCTAssertEqual(mentions.chips.count, 4)
        XCTAssertEqual(mentions.hidden, 7)
        // The most-said survives the cut.
        XCTAssertEqual(mentions.chips.first?.word, "Tired")
    }

    func testAverageLabelDropsAWholeNumbersDecimal() {
        XCTAssertEqual(PeriodSummary.averageLabel(8), "8")
        XCTAssertEqual(PeriodSummary.averageLabel(7.5), "7.5")
        XCTAssertEqual(PeriodSummary.averageLabel(0), "0")
    }
}

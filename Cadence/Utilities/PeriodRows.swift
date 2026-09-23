import Foundation

/// One stretch of days a summary page shows at a time — the last ten, the
/// last thirty, or everything since the app was first used — with its days
/// and the label that says which stretch it is ("Sep 12 – Sep 21").
struct PeriodRow: Identifiable, Equatable {
    let start: Date
    /// The start of the last day the period contains, not the exclusive end
    /// of it.
    let end: Date
    let key: String // yyyy-MM-dd of the first day
    let days: [DayRow]
    let label: String
    /// True while the period runs up to today, i.e. while its numbers are
    /// still moving. Every window the app shows now does.
    let isCurrent: Bool

    var id: String { key }
}

/// A rolling window of the last so-many days, the last of them being today.
/// Nothing is stepped through and nothing is picked: the window is always the
/// one ending now, which is why these pages carry no date bar.
enum TrailingRows {

    /// The last `days` days inclusive of today — ten days means today and the
    /// nine before it.
    static func row(days: Int, today: Date = Date()) -> PeriodRow {
        let count = max(1, days)
        let todayStart = Calendar.current.startOfDay(for: today)
        let start = Calendar.current.date(byAdding: .day, value: -(count - 1), to: todayStart)!
        return PeriodRows.row(start: start, dayCount: count,
                              label: PeriodRows.rangeLabel(from: start, to: todayStart, today: todayStart),
                              isCurrent: true, today: today)
    }
}

/// Everything on record: the first day anything was logged through today. A
/// fresh install has nothing behind it, so it reads as a single day — today —
/// rather than an empty card.
enum AllTimeRows {

    static func row(from firstDay: Date?, today: Date = Date()) -> PeriodRow {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: today)
        let start = min(calendar.startOfDay(for: firstDay ?? todayStart), todayStart)
        let count = (calendar.dateComponents([.day], from: start, to: todayStart).day ?? 0) + 1
        return PeriodRows.row(start: start, dayCount: max(1, count),
                              label: PeriodRows.rangeLabel(from: start, to: todayStart, today: todayStart),
                              isCurrent: true, today: today)
    }
}

/// Calendar months — 28 to 31 days, whatever the month holds.
enum MonthRows {

    /// The first of the month `date` falls in.
    static func start(ofMonthContaining date: Date) -> Date {
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.year, .month], from: calendar.startOfDay(for: date))
        return calendar.date(from: parts)!
    }

    /// The month holding `date`, with every one of its days — including the
    /// ones the month being lived hasn't reached yet.
    static func row(containing date: Date, today: Date = Date()) -> PeriodRow {
        let calendar = Calendar.current
        let monthStart = start(ofMonthContaining: date)
        let dayCount = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 30
        return PeriodRows.row(start: monthStart, dayCount: dayCount,
                              label: monthStart.formatted(.dateTime.month(.wide).year()),
                              isCurrent: monthStart == start(ofMonthContaining: today),
                              today: today)
    }
}

/// What the builders share: filling a period with its days.
enum PeriodRows {
    static func row(start: Date, dayCount: Int, label: String,
                    isCurrent: Bool, today: Date) -> PeriodRow {
        let calendar = Calendar.current
        let days = (0..<dayCount).map { index -> DayRow in
            DayRows.row(for: calendar.date(byAdding: .day, value: index, to: start)!, today: today)
        }
        return PeriodRow(start: start, end: days[dayCount - 1].date,
                         key: DayRows.key(for: start), days: days,
                         label: label, isCurrent: isCurrent)
    }

    /// "Sep 12 – Sep 21", and "Dec 3, 2025 – Sep 21" once the window reaches
    /// back into another year — the year is stated only when it changed, so
    /// the common case stays short.
    static func rangeLabel(from start: Date, to end: Date, today: Date) -> String {
        let calendar = Calendar.current
        let thisYear = calendar.component(.year, from: today)
        func label(_ date: Date) -> String {
            calendar.component(.year, from: date) == thisYear
                ? date.formatted(.dateTime.month(.abbreviated).day())
                : date.formatted(.dateTime.month(.abbreviated).day().year())
        }
        guard start != end else { return label(start) }
        return "\(label(start)) – \(label(end))"
    }
}

/// One habit's period: how it stood at the end of it, and which of its days
/// the habit was kept.
struct PeriodHabitStat: Equatable, Identifiable {
    /// The habit's id.
    let id: String
    /// Whether it was kept on each of the period's days, in order — the same
    /// order the day rows under it are in, so a habit's cells line up with
    /// the days they belong to.
    let days: [Bool]
    /// The streak it stood at when the period closed — as of today for the
    /// one still being lived, since a streak can't be read from days that
    /// haven't happened.
    let streak: Int

    /// Days of the period it was completed.
    var completed: Int { days.filter { $0 }.count }

    /// The share of the period's days it was kept, as a whole percentage.
    /// Measured against every day of the period, including any before the
    /// habit was added — over a stretch this long that is the honest figure,
    /// and the streaks beside it say what the recent run looks like.
    var percentKept: Int {
        days.isEmpty ? 0 : Int((Double(completed) / Double(days.count) * 100).rounded())
    }

    /// The longest run of days it was kept *inside* this period — a streak
    /// carried in from before it starts counting at the period's first day,
    /// which is what "longest this year" means.
    var longest: Int {
        var best = 0
        var run = 0
        for kept in days {
            run = kept ? run + 1 : 0
            best = max(best, run)
        }
        return best
    }

    /// Kept every day of the period.
    var isSuper: Bool { !days.isEmpty && completed == days.count }
}

/// What one period adds up to: the sleep and habit totals the card's stat
/// rows show, plus where each habit stood at the end of it.
struct PeriodStats: Equatable {
    /// Every night credited to a day of the period (bedtime through wake).
    var totalSleepMinutes: Int
    /// Nights with both ends recorded — the average's divisor, so a week with
    /// two nights logged averages those two rather than reading low over seven.
    var sleepNights: Int
    var habitsCompleted: Int
    /// Enabled habits, i.e. how many were on offer each day.
    var habitCount: Int
    /// Days of the period that have happened — all of them once it's over,
    /// and only up to today while it's being lived.
    var daysElapsed: Int
    /// Every enabled habit's period, in the order the Habit page lists them.
    var habits: [PeriodHabitStat]
    /// False for the period in progress: its numbers are still moving.
    var isComplete: Bool

    var averageSleepMinutes: Int? {
        sleepNights == 0 ? nil : totalSleepMinutes / sleepNights
    }

    /// Habits on offer across the days that have happened.
    var habitsPossible: Int { habitCount * daysElapsed }

    var averageHabits: Double {
        daysElapsed == 0 ? 0 : Double(habitsCompleted) / Double(daysElapsed)
    }

    /// The habits kept every day of the period. Empty until it is over, since
    /// the days left in it can't have been kept yet.
    var superHabitIds: [String] {
        habits.filter(\.isSuper).map(\.id)
    }
}

/// One session type's share of a period: everything logged to it, and what
/// that comes to per unit of the period — a day on a week's card, a week on a
/// month's, a month on a year's.
struct PeriodTypeStat: Equatable, Identifiable {
    /// The canonical type id, so pre-redesign history lands on its type.
    let id: String
    let totalMinutes: Int
    let averageMinutes: Int
}

/// The summary card's arithmetic, kept out of the view so it can be tested
/// without rendering anything. One set of rules for both pages: a month is a
/// longer week as far as any of this is concerned.
enum PeriodSummary {

    static func stats(period: PeriodRow, habitStore: HabitStore, sleepStore: SleepStore,
                      today: Date = Date()) -> PeriodStats {
        let todayStart = Calendar.current.startOfDay(for: today)
        let elapsed = period.days.filter { $0.date <= todayStart }

        var totalSleep = 0
        var nights = 0
        for day in period.days {
            guard let minutes = sleepStore.nightDuration(forDayKey: day.key) else { continue }
            totalSleep += minutes
            nights += 1
        }

        let habits = habitStore.enabledHabits
        let completed = elapsed.reduce(0) { $0 + habitStore.completedCount(on: $1.key) }
        // A finished period reports what the streak stood at once its last day
        // was over — strictly, so a habit dropped that day reads zero rather
        // than reporting the day before's run. The period being lived has no
        // end to read yet, so it reports the live streak, today's grace day
        // and all: a run carried in from before therefore reads the same in
        // both cards until today is ticked.
        let habitStats = habits.map { habit in
            PeriodHabitStat(
                id: habit.id,
                days: period.days.map { habitStore.isCompleted(habit.id, on: $0.key) },
                streak: period.isCurrent
                    ? habitStore.streak(for: habit.id, asOf: todayStart)
                    : habitStore.streak(for: habit.id, endingOn: period.end)
            )
        }

        return PeriodStats(
            totalSleepMinutes: totalSleep,
            sleepNights: nights,
            habitsCompleted: completed,
            habitCount: habits.count,
            daysElapsed: elapsed.count,
            habits: habitStats,
            isComplete: !period.isCurrent
        )
    }

    /// What each session type came to over the period, most time first —
    /// types with nothing logged to them are left out, since a table of zeroes
    /// says nothing the totals above it doesn't.
    ///
    /// Notes are moments rather than spans and carry no time, so they don't
    /// appear. `averageOver` is how many days one column of the table covers:
    /// a day, a week, or a month.
    static func typeStats(period: PeriodRow, statsByDay: [String: DailyStats],
                          averageOver unitDays: Double, today: Date = Date()) -> [PeriodTypeStat] {
        let todayStart = Calendar.current.startOfDay(for: today)
        let elapsed = period.days.filter { $0.date <= todayStart }
        var minutes: [String: Int] = [:]
        for day in elapsed {
            for entry in statsByDay[day.key]?.sessionLog ?? [] where !entry.isNote {
                minutes[SessionTypeConfig.canonicalTypeId(entry.category), default: 0]
                    += entry.durationMinutes
            }
        }
        let days = Double(max(1, elapsed.count))
        return minutes
            .map { PeriodTypeStat(id: $0.key, totalMinutes: $0.value,
                                  averageMinutes: Int(Double($0.value) / days * unitDays)) }
            .sorted { $0.totalMinutes != $1.totalMinutes
                ? $0.totalMinutes > $1.totalMinutes
                : $0.id < $1.id }
    }

    /// A figure to one decimal, and no decimal at all when it doesn't need
    /// one: "8" rather than "8.0", "7.5" as it is. Rounded before the test, so
    /// a hair under eight hours reads "8" rather than "8.0".
    static func averageLabel(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? "\(Int(rounded))" : String(format: "%.1f", rounded)
    }
}

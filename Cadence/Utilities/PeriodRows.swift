import Foundation

/// One stretch of days a summary page shows at a time — a Monday-to-Sunday
/// week, or a calendar month — with its days, the label the header bar leads
/// with ("Aug 24-30", "September 2026"), and whether it is the one being
/// lived, the only one whose numbers are still moving.
struct PeriodRow: Identifiable, Equatable {
    let start: Date
    /// The start of the last day the period contains, not the exclusive end
    /// of it.
    let end: Date
    let key: String // yyyy-MM-dd of the first day
    let days: [DayRow]
    let label: String
    let isCurrent: Bool

    var id: String { key }
}

/// Monday-to-Sunday weeks, regardless of locale: the week closes at Sunday
/// midnight, and the day rows read M T W T F S S, so a Sunday-first calendar
/// would put the week's last day at the top of its own card.
enum WeekRows {

    /// The Monday at or before `date`.
    static func start(ofWeekContaining date: Date) -> Date {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        // Calendar's weekday is 1 = Sunday; we want 0 = Monday … 6 = Sunday.
        let offset = (calendar.component(.weekday, from: day) + 5) % 7
        return calendar.date(byAdding: .day, value: -offset, to: day)!
    }

    /// The week holding `date`, with its seven days — including the ones the
    /// week being lived hasn't reached yet, so every card is the same shape.
    static func row(containing date: Date, today: Date = Date()) -> PeriodRow {
        let weekStart = start(ofWeekContaining: date)
        return PeriodRows.row(start: weekStart, dayCount: 7,
                              label: label(start: weekStart),
                              isCurrent: weekStart == start(ofWeekContaining: today),
                              today: today)
    }

    /// "Aug 24-30" inside one month, "Aug 31-Sep 6" across a boundary — the
    /// month is only repeated when it changed.
    static func label(start: Date) -> String {
        let calendar = Calendar.current
        let end = calendar.date(byAdding: .day, value: 6, to: start)!
        let startLabel = start.formatted(.dateTime.month(.abbreviated).day())
        if calendar.component(.month, from: start) == calendar.component(.month, from: end) {
            return "\(startLabel)-\(calendar.component(.day, from: end))"
        }
        return "\(startLabel)-\(end.formatted(.dateTime.month(.abbreviated).day()))"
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

/// Calendar years — every day from January 1st through December 31st.
enum YearRows {

    /// January 1st of the year `date` falls in.
    static func start(ofYearContaining date: Date) -> Date {
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.year], from: calendar.startOfDay(for: date))
        return calendar.date(from: parts)!
    }

    /// The year holding `date`, with every one of its days — including the
    /// ones the year being lived hasn't reached yet.
    static func row(containing date: Date, today: Date = Date()) -> PeriodRow {
        let calendar = Calendar.current
        let yearStart = start(ofYearContaining: date)
        let dayCount = calendar.range(of: .day, in: .year, for: yearStart)?.count ?? 365
        return PeriodRows.row(start: yearStart, dayCount: dayCount,
                              label: yearStart.formatted(.dateTime.year()),
                              isCurrent: yearStart == start(ofYearContaining: today),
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

/// Where a word the card counts came from, which is how the chip is iconed
/// and coloured.
enum PeriodMentionKind: String, CaseIterable, Equatable {
    case feeling, health, food, sleep, mood
}

/// One word said more than once over a period — a feeling picked after a
/// session, a symptom noted on waking, something eaten — with how many times
/// it came up.
struct PeriodMention: Equatable, Identifiable {
    let word: String
    let kind: PeriodMentionKind
    let count: Int

    var id: String { "\(kind.rawValue)|\(word.lowercased())" }
}

/// The period's words: the chips to show, and how many were left off the end.
struct PeriodMentions: Equatable {
    var chips: [PeriodMention]
    /// Words that didn't make the cut — reported rather than dropped
    /// silently, so the section never claims to be the whole picture.
    var hidden: Int

    static let empty = PeriodMentions(chips: [], hidden: 0)

    var isEmpty: Bool { chips.isEmpty }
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

    /// Everything the period was said to be: the feelings and symptoms picked
    /// after sessions, what went into the meals and how they sat, the nights'
    /// symptoms and the sessions' moods — counted, and ordered by how often
    /// each came up.
    ///
    /// Free-written notes are left out: they're sentences, not words, and a
    /// chip can't say what one meant. Words are matched without regard to
    /// case, and each keeps the spelling it was first written with. A word
    /// said in more than one context (Hungry, both before a meal and during a
    /// session) is counted once and takes the colour of whichever context
    /// said it most.
    static func mentions(period: PeriodRow, statsByDay: [String: DailyStats],
                         sleepStore: SleepStore, limit: Int = 12) -> PeriodMentions {
        var counted: [String: (word: String, total: Int, byKind: [PeriodMentionKind: Int])] = [:]

        func add(_ raw: String?, _ kind: PeriodMentionKind) {
            guard let word = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !word.isEmpty else { return }
            var entry = counted[word.lowercased()] ?? (word, 0, [:])
            entry.total += 1
            entry.byKind[kind, default: 0] += 1
            counted[word.lowercased()] = entry
        }

        for day in period.days {
            for entry in statsByDay[day.key]?.sessionLog ?? [] {
                guard let reflection = entry.reflection else { continue }
                reflection.feelings.forEach { add($0, .feeling) }
                reflection.health.forEach { add($0, .health) }
                if let mood = reflection.mood { add(mood.label, .mood) }
                if let food = reflection.food {
                    food.ingredients.forEach { add($0, .food) }
                    // How a meal sat is a symptom, whatever prompted it.
                    food.before.forEach { add($0, .health) }
                    food.after.forEach { add($0, .health) }
                }
            }
            sleepStore.entry(for: day.key)?.symptoms.forEach { add($0, .sleep) }
        }

        let ranked = counted.values
            .map { entry -> PeriodMention in
                let kinds = entry.byKind.sorted { left, right in
                    left.value != right.value
                        ? left.value > right.value
                        : order(of: left.key) < order(of: right.key)
                }
                return PeriodMention(word: entry.word, kind: kinds[0].key, count: entry.total)
            }
            .sorted { left, right in
                left.count != right.count
                    ? left.count > right.count
                    : left.word.localizedCaseInsensitiveCompare(right.word) == .orderedAscending
            }

        return PeriodMentions(chips: Array(ranked.prefix(limit)),
                              hidden: max(0, ranked.count - limit))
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

    /// Which kind wins a word said the same number of times in two contexts.
    private static func order(of kind: PeriodMentionKind) -> Int {
        PeriodMentionKind.allCases.firstIndex(of: kind) ?? PeriodMentionKind.allCases.count
    }

    /// A figure to one decimal, and no decimal at all when it doesn't need
    /// one: "8" rather than "8.0", "7.5" as it is. Rounded before the test, so
    /// a hair under eight hours reads "8" rather than "8.0".
    static func averageLabel(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? "\(Int(rounded))" : String(format: "%.1f", rounded)
    }
}

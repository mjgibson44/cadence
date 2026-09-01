import Foundation

/// One row of the Week page: a Monday-through-Sunday week with its seven
/// days, the label the card leads with ("Aug 24-30"), and whether it is the
/// week being lived — the only one whose numbers are still moving.
///
/// Monday-first regardless of locale: the week closes at Sunday midnight, and
/// the day rows read M T W T F S S, so a Sunday-first calendar would put the
/// week's last day at the top of its own card.
struct WeekRow: Identifiable, Equatable {
    let start: Date
    /// The start of Sunday — the last day the week contains, not the exclusive
    /// end of it.
    let end: Date
    let key: String // yyyy-MM-dd of the Monday
    let days: [DayRow]
    let label: String
    let isCurrent: Bool

    var id: String { key }
}

enum WeekRows {

    /// The Monday at or before `date`.
    static func start(ofWeekContaining date: Date, today: Date = Date()) -> Date {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        // Calendar's weekday is 1 = Sunday; we want 0 = Monday … 6 = Sunday.
        let offset = (calendar.component(.weekday, from: day) + 5) % 7
        return calendar.date(byAdding: .day, value: -offset, to: day)!
    }

    /// Chronological weeks from the one holding `earliest` (or `minimumWeeks`
    /// back, whichever is older) through the current week. Oldest first, so
    /// this week sits at the bottom the way today does on the Day page.
    static func rows(from earliest: Date?, minimumWeeks: Int = 4, today: Date = Date()) -> [WeekRow] {
        let calendar = Calendar.current
        let currentStart = start(ofWeekContaining: today, today: today)
        let fallbackStart = calendar.date(byAdding: .day, value: -7 * (minimumWeeks - 1), to: currentStart)!
        var weekStart = fallbackStart
        if let earliest {
            weekStart = min(start(ofWeekContaining: earliest, today: today), fallbackStart)
        }

        var rows: [WeekRow] = []
        while weekStart <= currentStart {
            let days = (0..<7).map { index -> DayRow in
                DayRows.row(for: calendar.date(byAdding: .day, value: index, to: weekStart)!, today: today)
            }
            rows.append(WeekRow(
                start: weekStart,
                end: days[6].date,
                key: DayRows.key(for: weekStart),
                days: days,
                label: label(start: weekStart, end: days[6].date),
                isCurrent: weekStart == currentStart
            ))
            weekStart = calendar.date(byAdding: .day, value: 7, to: weekStart)!
        }
        return rows
    }

    /// "Aug 24-30" inside one month, "Aug 31-Sep 6" across a boundary — the
    /// month is only repeated when it changed.
    static func label(start: Date, end: Date) -> String {
        let calendar = Calendar.current
        let startLabel = start.formatted(.dateTime.month(.abbreviated).day())
        if calendar.component(.month, from: start) == calendar.component(.month, from: end) {
            return "\(startLabel)-\(calendar.component(.day, from: end))"
        }
        return "\(startLabel)-\(end.formatted(.dateTime.month(.abbreviated).day()))"
    }
}

/// One habit's week: how it stood at the end of it, and how many of the
/// seven days it was kept.
struct WeekHabitStat: Equatable, Identifiable {
    /// The habit's id.
    let id: String
    /// Days of the week it was completed, out of seven.
    let completed: Int
    /// The streak it stood at when the week closed — as of today for the week
    /// still being lived, since a streak can't be read from days that haven't
    /// happened.
    let streak: Int

    /// Kept every day of the week.
    var isSuper: Bool { completed == 7 }
}

/// What one week adds up to: the sleep and habit totals the card's stat rows
/// show, plus where each habit stood at the end of it.
struct WeekStats: Equatable {
    /// Every night credited to a day of the week (bedtime through wake).
    var totalSleepMinutes: Int
    /// Nights with both ends recorded — the average's divisor, so a week with
    /// two nights logged averages those two rather than reading low over seven.
    var sleepNights: Int
    var habitsCompleted: Int
    /// Enabled habits, i.e. how many were on offer each day.
    var habitCount: Int
    /// Days of the week that have happened — seven once it's over, and only
    /// Monday through today while it's being lived.
    var daysElapsed: Int
    /// Every enabled habit's week, in the order the Habit page lists them.
    var habits: [WeekHabitStat]
    /// False for the week in progress: its numbers are still moving.
    var isComplete: Bool

    var averageSleepMinutes: Int? {
        sleepNights == 0 ? nil : totalSleepMinutes / sleepNights
    }

    /// Habits on offer across the days that have happened.
    var habitsPossible: Int { habitCount * daysElapsed }

    var averageHabits: Double {
        daysElapsed == 0 ? 0 : Double(habitsCompleted) / Double(daysElapsed)
    }

    /// The habits kept every day of the week. Empty until the week is over,
    /// since the days left in it can't have been kept yet.
    var superHabitIds: [String] {
        habits.filter(\.isSuper).map(\.id)
    }
}

/// Where a word the week card counts came from, which is how the chip is
/// iconed and coloured.
enum WeekMentionKind: String, CaseIterable, Equatable {
    case feeling, health, food, sleep, mood
}

/// One word said more than once over a week — a feeling picked after a
/// session, a symptom noted on waking, something eaten — with how many times
/// it came up.
struct WeekMention: Equatable, Identifiable {
    let word: String
    let kind: WeekMentionKind
    let count: Int

    var id: String { "\(kind.rawValue)|\(word.lowercased())" }
}

/// The week's words: the chips to show, and how many were left off the end.
struct WeekMentions: Equatable {
    var chips: [WeekMention]
    /// Words that didn't make the cut — reported rather than dropped
    /// silently, so the section never claims to be the whole picture.
    var hidden: Int

    static let empty = WeekMentions(chips: [], hidden: 0)

    var isEmpty: Bool { chips.isEmpty }
}

/// The week card's arithmetic, kept out of the view so it can be tested
/// without rendering anything.
enum WeekSummary {

    static func stats(week: WeekRow, habitStore: HabitStore, sleepStore: SleepStore,
                      today: Date = Date()) -> WeekStats {
        let todayStart = Calendar.current.startOfDay(for: today)
        let elapsed = week.days.filter { $0.date <= todayStart }

        var totalSleep = 0
        var nights = 0
        for day in week.days {
            guard let minutes = sleepStore.nightDuration(forDayKey: day.key) else { continue }
            totalSleep += minutes
            nights += 1
        }

        let habits = habitStore.enabledHabits
        let completed = elapsed.reduce(0) { $0 + habitStore.completedCount(on: $1.key) }
        // A finished week reports what the streak stood at once its Sunday was
        // over — strictly, so a habit dropped that Sunday reads zero rather
        // than reporting the Saturday's run. The week being lived has no end
        // to read yet, so it reports the live streak, today's grace day and
        // all: a run carried out of last week therefore reads the same in
        // both cards until today is ticked.
        let habitStats = habits.map { habit in
            WeekHabitStat(
                id: habit.id,
                completed: week.days.filter { habitStore.isCompleted(habit.id, on: $0.key) }.count,
                streak: week.isCurrent
                    ? habitStore.streak(for: habit.id, asOf: todayStart)
                    : habitStore.streak(for: habit.id, endingOn: week.end)
            )
        }

        return WeekStats(
            totalSleepMinutes: totalSleep,
            sleepNights: nights,
            habitsCompleted: completed,
            habitCount: habits.count,
            daysElapsed: elapsed.count,
            habits: habitStats,
            isComplete: !week.isCurrent
        )
    }

    /// Everything the week was said to be: the feelings and symptoms picked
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
    static func mentions(week: WeekRow, statsByDay: [String: DailyStats],
                         sleepStore: SleepStore, limit: Int = 12) -> WeekMentions {
        var counted: [String: (word: String, total: Int, byKind: [WeekMentionKind: Int])] = [:]

        func add(_ raw: String?, _ kind: WeekMentionKind) {
            guard let word = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !word.isEmpty else { return }
            var entry = counted[word.lowercased()] ?? (word, 0, [:])
            entry.total += 1
            entry.byKind[kind, default: 0] += 1
            counted[word.lowercased()] = entry
        }

        for day in week.days {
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
            .map { entry -> WeekMention in
                let kinds = entry.byKind.sorted { left, right in
                    left.value != right.value
                        ? left.value > right.value
                        : order(of: left.key) < order(of: right.key)
                }
                return WeekMention(word: entry.word, kind: kinds[0].key, count: entry.total)
            }
            .sorted { left, right in
                left.count != right.count
                    ? left.count > right.count
                    : left.word.localizedCaseInsensitiveCompare(right.word) == .orderedAscending
            }

        return WeekMentions(chips: Array(ranked.prefix(limit)),
                            hidden: max(0, ranked.count - limit))
    }

    /// Which kind wins a word said the same number of times in two contexts.
    private static func order(of kind: WeekMentionKind) -> Int {
        WeekMentionKind.allCases.firstIndex(of: kind) ?? WeekMentionKind.allCases.count
    }

    /// The habit averages' figure: "8" on a whole number, "7.5" otherwise —
    /// the same rule the sleep hours follow.
    static func averageLabel(_ value: Double) -> String {
        value == value.rounded() ? "\(Int(value))" : String(format: "%.1f", value)
    }
}

import Foundation

/// The figures the phone's Home cards lead with, and the Sleep page's nights —
/// worked out here so the cards only draw, and so the arithmetic can be
/// tested without rendering anything.
enum HomeSummary {

    // MARK: - Nights

    /// One night, filed under the morning it ended.
    struct Night: Equatable, Identifiable {
        let date: Date
        let key: String
        /// Minutes from that morning's midnight; bedtime is negative when it
        /// fell the evening before, as `SleepEntry` keeps it.
        let bedMinutes: Int?
        let wakeMinutes: Int?
        /// Nil until both ends are in.
        let minutes: Int?

        var id: String { key }
    }

    /// The nights ending on each of the last `count` mornings, oldest first,
    /// today's last. A morning with nothing logged is still there, empty, so
    /// a missed night reads as one rather than closing up the gap.
    static func nights(count: Int, sleepStore: SleepStore, today: Date = Date(),
                       calendar: Calendar = .current) -> [Night] {
        let todayStart = calendar.startOfDay(for: today)
        return (0..<max(0, count)).reversed().compactMap { back in
            guard let date = calendar.date(byAdding: .day, value: -back, to: todayStart) else { return nil }
            return night(on: date, key: DayKey.key(for: date), sleepStore: sleepStore)
        }
    }

    /// The nights ending on each of `days`' mornings, in the same order.
    static func nights(days: [DayRow], sleepStore: SleepStore) -> [Night] {
        days.map { night(on: $0.date, key: $0.key, sleepStore: sleepStore) }
    }

    private static func night(on date: Date, key: String, sleepStore: SleepStore) -> Night {
        let entry = sleepStore.entry(for: key)
        return Night(date: date, key: key, bedMinutes: entry?.bedMinutes,
                     wakeMinutes: entry?.wakeMinutes, minutes: entry?.nightDurationMinutes)
    }

    /// The mean of the nights that have one, or nil when none do.
    static func average(_ values: [Int?]) -> Int? {
        let known = values.compactMap { $0 }
        guard !known.isEmpty else { return nil }
        return Int((Double(known.reduce(0, +)) / Double(known.count)).rounded())
    }

    // MARK: - Days

    /// The first day anything was logged — a session, a night or a habit
    /// ticked — which is where everything on record starts.
    static func firstRecordedDay(statsStore: StatsStore, sleepStore: SleepStore,
                                 habitStore: HabitStore) -> Date? {
        [statsStore.allDays.map(\.date).min().flatMap(DayRows.date(for:)),
         sleepStore.earliestDate,
         habitStore.earliestCompletionDate].compactMap { $0 }.min()
    }

    /// What each day of a period came to, type by type, in the order the
    /// types are listed — oldest day first, and nothing for a day not yet
    /// reached. Notes carry no time, so they add nothing.
    static func dayTotals(period: PeriodRow, statsByDay: [String: DailyStats],
                          typeOrder: [String], today: Date = Date()) -> [[TypeMinutes]] {
        let todayStart = Calendar.current.startOfDay(for: today)
        return period.days.map { day in
            guard day.date <= todayStart else { return [] }
            var minutes: [String: Int] = [:]
            for entry in statsByDay[day.key]?.sessionLog ?? [] where !entry.isNote {
                minutes[SessionTypeConfig.canonicalTypeId(entry.category), default: 0] += entry.durationMinutes
            }
            let ordered = typeOrder.compactMap { id in minutes[id].map { TypeMinutes(typeId: id, minutes: $0) } }
            let rest = minutes.keys.filter { !typeOrder.contains($0) }.sorted()
                .map { TypeMinutes(typeId: $0, minutes: minutes[$0] ?? 0) }
            return (ordered + rest).filter { $0.minutes > 0 }
        }
    }

    /// Everything logged across a period's days so far.
    static func trackedMinutes(_ totals: [[TypeMinutes]]) -> Int {
        totals.reduce(0) { $0 + $1.reduce(0) { $0 + $1.minutes } }
    }

    /// A day's worth, on average, over the days of a period that have
    /// happened.
    static func dailyAverage(_ totals: [[TypeMinutes]], period: PeriodRow,
                             today: Date = Date()) -> Int {
        let todayStart = Calendar.current.startOfDay(for: today)
        let elapsed = max(1, period.days.filter { $0.date <= todayStart }.count)
        return trackedMinutes(totals) / elapsed
    }
}

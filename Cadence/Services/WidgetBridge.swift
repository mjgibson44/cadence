import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Publishes the widget snapshot into the app group.
///
/// Building it is a pure function of the stores, so it can be tested without
/// touching a container; writing it is best-effort and silent, because a
/// device with no app-group entitlement (macOS today) simply has nothing to
/// publish to and that is not an error.
enum WidgetBridge {

    // MARK: - Building

    /// Everything the widgets show, derived from the stores as they stand.
    ///
    /// `now` is injectable so a test can ask what a given Wednesday afternoon
    /// looks like rather than what today happens to be.
    static func snapshot(
        statsStore: StatsStore,
        habitStore: HabitStore,
        sleepStore: SleepStore,
        sessionTypeStore: SessionTypeStore,
        active: Session?,
        suggestion: SessionSuggestion?,
        now: Date = Date()
    ) -> WidgetSnapshot {
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: now)
        // Oldest first, ending today: the order every `kept` array and every
        // day row is in, so an index means the same thing everywhere.
        let dayDates: [Date] = (0..<14).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: todayStart)
        }
        let dayKeys = dayDates.map(DayKey.key(for:))
        let trailKeys: [String] = (0..<HabitBrief.trailLength).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: todayStart).map(DayKey.key(for:))
        }
        var statsByDay = Dictionary(
            statsStore.allDays.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last }
        )
        // Today's log lives on `today` until it saves, as Home reads it.
        statsByDay[statsStore.today.date] = statsStore.today
        let typeOrder = sessionTypeStore.orderedTypes.map(\.id)

        let days = zip(dayDates, dayKeys).map { date, key in
            dayBrief(key: key, dayStart: date,
                     stats: statsByDay[key], sleepStore: sleepStore)
        }

        let weekStart = DayKey.startOfWeek(containing: todayStart)
        let weekKeys = (0..<7).compactMap {
            calendar.date(byAdding: .day, value: $0, to: weekStart).map(DayKey.key(for:))
        }
        // Only nights with both ends recorded count, so a week with two
        // logged doesn't average as though it had seven.
        let nights = weekKeys.compactMap { sleepStore.nightDuration(forDayKey: $0) }

        return WidgetSnapshot(
            generatedAt: now,
            types: sessionTypeStore.orderedTypes.map {
                TypeBrief(id: $0.id, name: $0.name, icon: $0.icon, colorName: $0.colorName)
            },
            days: days,
            todayKey: DayKey.key(for: todayStart),
            weekStartKey: DayKey.key(for: weekStart),
            active: active.map {
                ActiveBrief(typeId: $0.typeId, startDate: $0.startDate,
                            targetEndDate: $0.targetEndDate, totalDuration: $0.totalDuration)
            },
            suggestion: suggestion.map {
                SuggestionBrief(typeId: $0.config.id, minutes: $0.minutes, reason: $0.reason)
            },
            habits: habitStore.enabledHabits.map { habit in
                HabitBrief(
                    id: habit.id, name: habit.name, icon: habit.icon,
                    colorName: habit.colorName,
                    kept: dayKeys.map { habitStore.isCompleted(habit.id, on: $0) },
                    trail: trailKeys.map { habitStore.isCompleted(habit.id, on: $0) },
                    // asOf, not endingOn: today's grace day is the difference
                    // between "still open" and "broken", and a widget that got
                    // that wrong would be wrong all morning, every morning.
                    streak: habitStore.streak(for: habit.id, asOf: now)
                )
            },
            weekSleepMinutes: nights.reduce(0, +),
            weekSleepNights: nights.count,
            // The same arithmetic Home's cards do, so a card and the widget
            // copied from it can't disagree.
            nights: HomeSummary.nights(count: WidgetSnapshot.windowLength,
                                       sleepStore: sleepStore, today: now).map(\.minutes),
            dayTotals: HomeSummary.dayTotals(
                period: TrailingRows.row(days: WidgetSnapshot.windowLength, today: now),
                statsByDay: statsByDay, typeOrder: typeOrder, today: now
            ),
            allTime: allTime(statsStore: statsStore, habitStore: habitStore,
                             sleepStore: sleepStore, statsByDay: statsByDay, now: now)
        )
    }

    /// Everything on record, as the Summary card adds it up.
    private static func allTime(statsStore: StatsStore, habitStore: HabitStore,
                                sleepStore: SleepStore, statsByDay: [String: DailyStats],
                                now: Date) -> AllTimeBrief {
        let period = AllTimeRows.row(
            from: HomeSummary.firstRecordedDay(statsStore: statsStore, sleepStore: sleepStore,
                                               habitStore: habitStore),
            today: now)
        let stats = PeriodSummary.typeStats(period: period, statsByDay: statsByDay,
                                            averageOver: 1, today: now)
        return AllTimeBrief(
            startKey: period.key,
            dayCount: period.days.count,
            totalMinutes: stats.reduce(0) { $0 + $1.totalMinutes },
            types: stats.prefix(AllTimeBrief.typeLimit)
                .map { TypeMinutes(typeId: $0.id, minutes: $0.totalMinutes) })
    }

    /// One day, as minutes from its own midnight.
    private static func dayBrief(key: String, dayStart: Date,
                                 stats: DailyStats?, sleepStore: SleepStore) -> DayBrief {
        var spans: [SpanBrief] = []
        var minutes: [String: Int] = [:]
        for entry in stats?.sessionLog ?? [] where !entry.isNote {
            let typeId = SessionTypeConfig.canonicalTypeId(entry.category)
            minutes[typeId, default: 0] += entry.durationMinutes
            let start = Int(entry.startDate.timeIntervalSince(dayStart) / 60)
            var end = Int(entry.endDate.timeIntervalSince(dayStart) / 60)
            // A session that ran past midnight is still filed under the day it
            // started, so its tail is clamped rather than wrapped round to the
            // small hours of the same morning.
            end = min(end, 24 * 60)
            guard end > start, start < 24 * 60 else { continue }
            spans.append(SpanBrief(typeId: typeId,
                                   span: MinuteSpan(start: max(0, start), end: end)))
        }
        return DayBrief(
            key: key,
            spans: spans.sorted { $0.span.start < $1.span.start },
            sleep: sleepStore.intervals(forDayKey: key)
                .map { MinuteSpan(start: $0.startMinute, end: $0.endMinute) },
            minutesByType: minutes
        )
    }

    // MARK: - Publishing

    /// Coalesces bursts. Saving a reflection fires several store edits inside
    /// a second, and each one would otherwise re-encode and re-write the file.
    private static var pending: DispatchWorkItem?

    static func publish(_ snapshot: WidgetSnapshot) {
        pending?.cancel()
        let work = DispatchWorkItem { write(snapshot) }
        pending = work
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// Writes now, skipping the debounce. For the paths that must land before
    /// the process might not get another turn.
    static func publishNow(_ snapshot: WidgetSnapshot) {
        pending?.cancel()
        pending = nil
        write(snapshot)
    }

    private static func write(_ snapshot: WidgetSnapshot) {
        // No container means no app-group entitlement, which is the normal
        // case on macOS: the Mac's menu bar popover runs in-process and needs
        // nothing published. Not an error, and not worth a log line.
        guard let url = SharedContainer.snapshotURL,
              let data = try? JSONEncoder().encode(snapshot) else { return }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            return
        }
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}

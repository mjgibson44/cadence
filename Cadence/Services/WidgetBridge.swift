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
        lockedBefore: Date? = nil,
        now: Date = Date()
    ) -> WidgetSnapshot {
        // The days before the free fortnight, while Lantern isn't unlocked:
        // left out of what's written, so no widget can show them.
        let isLocked = { (date: Date) in lockedBefore.map { date < $0 } ?? false }
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: now)
        // Oldest first, ending today: the order every `kept` array and every
        // day row is in, so an index means the same thing everywhere.
        let dayDates: [Date] = (0..<14).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: todayStart)
        }
        let dayKeys = dayDates.map(DayKey.key(for:))
        let trailDates: [Date] = (0..<HabitBrief.trailLength).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: todayStart)
        }
        let trailKeys = trailDates.map(DayKey.key(for:))
        // As the app shows them: no sessions of a type since deleted.
        var statsByDay = Dictionary(
            statsStore.allDays.map { ($0.date, sessionTypeStore.shown($0)) },
            uniquingKeysWith: { _, last in last }
        )
        // Today's log lives on `today` until it saves, as Home reads it.
        statsByDay[statsStore.today.date] = sessionTypeStore.shown(statsStore.today)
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
                    trail: zip(trailDates, trailKeys).map { date, key in
                        !isLocked(date) && habitStore.isCompleted(habit.id, on: key)
                    },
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
                                       sleepStore: sleepStore, today: now)
                .map { isLocked($0.date) ? nil : $0.minutes },
            dayTotals: zip(trailDates, HomeSummary.dayTotals(
                period: TrailingRows.row(days: WidgetSnapshot.windowLength, today: now),
                statsByDay: statsByDay, typeOrder: typeOrder, today: now
            )).map { date, totals in isLocked(date) ? [] : totals },
            // Locked, the open fortnight's totals stand in for everything's.
            allTime: allTime(statsStore: statsStore, habitStore: habitStore,
                             sleepStore: sleepStore, statsByDay: statsByDay,
                             from: lockedBefore, now: now),
            lockedBeforeKey: lockedBefore.map(DayKey.key(for:))
        )
    }

    /// Everything on record, as the Summary card adds it up — or from
    /// `from` on, while the days before it are locked.
    private static func allTime(statsStore: StatsStore, habitStore: HabitStore,
                                sleepStore: SleepStore, statsByDay: [String: DailyStats],
                                from lockedBefore: Date?, now: Date) -> AllTimeBrief {
        let everything = AllTimeRows.row(
            from: HomeSummary.firstRecordedDay(statsStore: statsStore, sleepStore: sleepStore,
                                               habitStore: habitStore),
            today: now)
        let period = everything.opening(from: lockedBefore) ?? everything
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
        // Tests and the screenshot demo leave the real widgets alone.
        guard !SyncService.isRunningTests,
              let url = SharedContainer.snapshotURL,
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

import SwiftUI

/// Everything the widgets render, and nothing else.
///
/// Derived from the stores rather than shared with them. The alternative —
/// moving `StatsStore` and friends into the app-group container — would touch
/// every store, need a rename-class migration of exactly the kind
/// `LegacyDefaults` exists to clean up after, and hand a second process write
/// access to data that syncs. This is read-only, a few KB, and rebuildable
/// from scratch at any moment, so it can never be the reason data is lost.
///
/// **The one invariant that makes the clocks work: instants, never
/// countdowns.** `ActiveBrief` carries `targetEndDate`, not `remaining`, so a
/// widget renders with `Text(timerInterval:)` and
/// `ProgressView(timerInterval:)` and ticks on its own — no timeline entry per
/// second, and "+5m" costs one publish rather than one every second after it.
/// The sit/stand clock (`PostureState`) follows the same rule, for the same
/// reason.
struct WidgetSnapshot: Codable, Equatable {

    /// Bumped when a field the widgets rely on changes meaning. A snapshot
    /// from a newer app than the extension is ignored rather than
    /// mis-rendered; the next publish from the matching build replaces it.
    static let currentVersion = 3

    /// How far back Home's cards look, and the medium widgets that copy
    /// them. The small ones show the newer half.
    static let windowLength = 28

    var version: Int = WidgetSnapshot.currentVersion
    var generatedAt: Date
    /// Session types in the order the app lists them.
    var types: [TypeBrief]
    /// The last 14 days, oldest first, ending on `todayKey`. Days the app
    /// hasn't reached are simply absent, which is how a widget knows to draw
    /// them as unlived rather than empty.
    var days: [DayBrief]
    var todayKey: String
    /// The Monday of the week containing today.
    var weekStartKey: String
    var active: ActiveBrief?
    var suggestion: SuggestionBrief?
    var habits: [HabitBrief]
    /// Sleep over the current week — total, and the count of nights with both
    /// ends recorded, which is the average's divisor.
    var weekSleepMinutes: Int
    var weekSleepNights: Int
    /// Each of the last `windowLength` nights, oldest first, the last being
    /// the one that ended this morning; nil where either end is missing, so
    /// a missed night keeps its place rather than closing up the gap.
    var nights: [Int?]
    /// What each of the last `windowLength` days came to, type by type in
    /// the app's order, oldest first and ending today. Totals only — the
    /// spans behind them are what `days` is for, and only a fortnight of
    /// those is worth carrying.
    var dayTotals: [[TypeMinutes]]
    /// Everything on record, for the Summary card.
    var allTime: AllTimeBrief
    /// The free fortnight's first day, while Lantern isn't unlocked and the
    /// days before it are held back. Those days are left out of everything
    /// above — not just undrawn — and the widgets put a panel where they'd
    /// be. Nil when nothing is locked, and in snapshots from before there
    /// was anything to lock.
    var lockedBeforeKey: String? = nil

    /// How many of the last `count` days, ending today, are locked.
    func lockedCount(lastDays count: Int) -> Int {
        guard let lockedBeforeKey, let lockedBefore = DayKey.date(for: lockedBeforeKey),
              let today = DayKey.date(for: todayKey),
              let open = Calendar.current.dateComponents([.day], from: lockedBefore, to: today).day
        else { return 0 }
        return max(0, min(count, count - (open + 1)))
    }

    /// What a widget's panel says, standing in for the locked days.
    var lockedMessage: String? {
        lockedBeforeKey.flatMap(DayKey.date(for:)).map(LockedDays.message(before:))
    }

    // MARK: - Reading it

    func type(_ id: String) -> TypeBrief? {
        types.first { $0.id == id }
    }

    func day(_ key: String) -> DayBrief? {
        days.first { $0.key == key }
    }

    var today: DayBrief? { day(todayKey) }

    /// The seven keys of the current week, Monday first. Keys past today have
    /// no `DayBrief` behind them, on purpose.
    var weekKeys: [String] {
        guard let start = DayKey.date(for: weekStartKey) else { return [] }
        return (0..<7).compactMap {
            Calendar.current.date(byAdding: .day, value: $0, to: start).map(DayKey.key(for:))
        }
    }

    /// True once the day is past today — the widget draws these emptier
    /// rather than leaving them out, so every card keeps the same shape.
    func isFuture(_ key: String) -> Bool { key > todayKey }

    var habitsKeptToday: Int {
        habits.filter { $0.keptToday }.count
    }

    /// Minutes logged to one type today.
    func minutesToday(_ typeId: String) -> Int {
        today?.minutesByType[typeId] ?? 0
    }

    // MARK: - Loading it

    static func load() -> WidgetSnapshot? {
        guard let url = SharedContainer.snapshotURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(WidgetSnapshot.self, from: data),
              decoded.version == currentVersion
        else { return nil }
        return decoded
    }
}

/// Minutes logged to one type.
struct TypeMinutes: Codable, Equatable {
    var typeId: String
    var minutes: Int
}

/// Everything on record, from the first day anything was logged through
/// today.
struct AllTimeBrief: Codable, Equatable {
    /// The first day on record; today, on a fresh install.
    var startKey: String
    /// Days from `startKey` through today, both counted.
    var dayCount: Int
    var totalMinutes: Int
    /// The biggest few types, biggest first.
    var types: [TypeMinutes]

    /// How many types are carried — more than either card size shows.
    static let typeLimit = 6
}

/// A session type: what a widget needs to draw one, and nothing about how it
/// behaves.
struct TypeBrief: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    /// SF Symbol name; `TypeIcon` swaps in the custom asset where one exists.
    var icon: String
    var colorName: NamedColor

    var color: Color { colorName.color }
}

/// A stretch of a day, in minutes from that day's midnight. Minutes rather
/// than `Date`s because every widget that draws one is positioning it across a
/// 24-hour track, and a span that crossed midnight would be two spans anyway.
struct MinuteSpan: Codable, Equatable, Hashable {
    var start: Int
    var end: Int

    var length: Int { max(0, end - start) }
    /// Where this sits across the day, 0...1.
    var fraction: (start: Double, length: Double) {
        (Double(start) / 1440, Double(max(0, end - start)) / 1440)
    }
}

struct SpanBrief: Codable, Equatable, Hashable, Identifiable {
    var typeId: String
    var span: MinuteSpan

    var id: String { "\(typeId)|\(span.start)|\(span.end)" }
}

/// One lived day. Notes and meals carry no time and are left out — everything
/// here is something that took a stretch of the clock.
struct DayBrief: Codable, Equatable, Identifiable {
    var key: String
    var spans: [SpanBrief]
    /// Asleep ranges, as the Day grid paints them: this morning's tail, plus
    /// the evening the *next* day's entry credits back once it's logged.
    var sleep: [MinuteSpan]
    var minutesByType: [String: Int]

    var id: String { key }

    var totalMinutes: Int { minutesByType.values.reduce(0, +) }
}

/// The running session. No countdown — see the note on `WidgetSnapshot`.
struct ActiveBrief: Codable, Equatable {
    var typeId: String
    var startDate: Date
    var targetEndDate: Date
    var totalDuration: TimeInterval

    /// Past the target the app keeps the session running and counts the
    /// overtime up; a widget has to be able to tell, and can, from the dates.
    func isOvertime(at now: Date = Date()) -> Bool {
        now >= targetEndDate
    }

    func progress(at now: Date = Date()) -> Double {
        guard totalDuration > 0 else { return 1 }
        return min(1, max(0, now.timeIntervalSince(startDate) / totalDuration))
    }
}

/// What `suggestedNextSession()` says to do next, including the sentence it
/// already writes about why.
struct SuggestionBrief: Codable, Equatable {
    var typeId: String
    var minutes: Int
    var reason: String?
}

/// One habit, with its own colour and icon — which is what the model carries,
/// and flattening them to the accent would throw half of it away.
struct HabitBrief: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var icon: String
    var colorName: NamedColor
    /// Kept on each of the snapshot's 14 days, in the same order.
    var kept: [Bool]
    /// Kept on each of the last `trailLength` days, oldest first, ending
    /// today — longer than `kept` because a habit's own history is one bit a
    /// day, where a `DayBrief` is every span in it. For the habit trail,
    /// which has room for more days than the rest of the snapshot carries.
    var trail: [Bool]
    /// What `HabitStore.streak(for:asOf:)` says — **with today's grace day**.
    /// At 2pm a night-time habit is necessarily still unticked, and a widget
    /// that read that as a broken run would be lying.
    var streak: Int

    static let trailLength = WidgetSnapshot.windowLength

    var color: Color { colorName.color }

    /// The last of `kept` is today, by construction.
    var keptToday: Bool { kept.last ?? false }

    /// A live run that today hasn't renewed yet. The grace day is what makes
    /// this a useful state rather than a broken one.
    var isAtRisk: Bool { streak > 0 && !keptToday }

    /// Kept on each of the seven days of `snapshot.weekKeys`; nil for a day
    /// the week hasn't reached.
    func week(in snapshot: WidgetSnapshot) -> [Bool?] {
        snapshot.weekKeys.map { key in
            guard !snapshot.isFuture(key) else { return nil }
            guard let index = snapshot.days.firstIndex(where: { $0.key == key }) else { return false }
            return index < kept.count ? kept[index] : false
        }
    }
}

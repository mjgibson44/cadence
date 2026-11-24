import Foundation

/// How far back Lantern looks without the unlock: the last fourteen days.
///
/// Everything in Lantern is free to use; what the purchase buys is the past.
/// Once there's more than a fortnight behind someone, every page that looks
/// back — Home's cards, Habits, Sleep, Sessions, Summary, the widgets and
/// Search — shows the open days and, where the older ones would be, a panel
/// saying why they aren't (`LockedDays`). The figures are worked out from the
/// open days alone, so a 28-day average can't give the hidden ones away. A
/// page with no open days at all — a day, week or month gone by, or a year —
/// shows the unlock card instead. Nothing is deleted or stops syncing; it
/// just isn't shown.
enum HistoryWindow {
    static let days = LockedDays.freeDays

    /// Whether Lantern sells the unlock at all. Off for 1.0, which ships
    /// free with every day showing: no locked panels, no Unlock buttons, no
    /// Settings section. The store still starts, so the early-user flags it
    /// keeps — TestFlight, history older than the download — are already in
    /// place the day this is switched on.
    ///
    /// A `var` so the tests that cover the paywall can turn it on.
    static var sellsUnlock = false

    /// The first day still inside the window — the start of the fourteen days
    /// that end today, as `TrailingRows` counts them.
    static func start(today now: Date = Date()) -> Date {
        let calendar = Calendar.current
        return calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: now))!
    }

    /// Where the locked days end: the window's first day, while there's
    /// anything older to hold back. Nil when nothing is locked — bought,
    /// early, or not a fortnight in yet, so the first two weeks are the
    /// whole app.
    static func lockedBefore(firstRecordedDay: Date?, hasFullHistory: Bool,
                             today now: Date = Date()) -> Date? {
        guard !hasFullHistory, let first = firstRecordedDay else { return nil }
        let windowStart = start(today: now)
        return Calendar.current.startOfDay(for: first) < windowStart ? windowStart : nil
    }
}

extension PeriodRow {
    /// The stretch's days from `date` on — the ones the figures may be
    /// worked out from. Itself when nothing is locked or it all falls after
    /// `date`; nil when none of it does.
    func opening(from date: Date?) -> PeriodRow? {
        guard let date, start < date else { return self }
        let open = days.filter { $0.date >= date }
        guard let first = open.first, let last = open.last else { return nil }
        return PeriodRow(start: first.date, end: last.date, key: first.key, days: open,
                         label: label, isCurrent: isCurrent)
    }

    /// How many of its days fall before `date`: the ones a panel stands in
    /// for.
    func lockedCount(before date: Date?) -> Int {
        guard let date else { return 0 }
        return days.filter { $0.date < date }.count
    }
}

/// Who was using Lantern before it was sold, and so is never asked to buy it.
///
/// Three ways to tell, any one enough:
/// - This copy isn't from the App Store — a TestFlight build, or one built
///   here. (`nil`, not known yet, counts too: a lock flashed at someone who
///   turns out never to see one is worse than a free look for a second.)
/// - Some TestFlight or local copy on this Apple ID has said so, through
///   iCloud: it sets a flag every time it runs, so a tester who moves to the
///   App Store version brings it with them.
/// - The history goes back before this Apple ID first downloaded Lantern
///   from the App Store. A week's grace, since a new customer may well log
///   last night's sleep, or tick off yesterday's habits, on their first day.
enum EarlyAccess {
    enum Build: Equatable {
        case appStore, testFlight, local
    }

    static let graceDays = 7

    static func isEarly(build: Build?, flagged: Bool, firstRecordedDay: Date?,
                        firstDownload: Date?) -> Bool {
        guard build == .appStore else { return true }
        if flagged { return true }
        guard let first = firstRecordedDay, let download = firstDownload else { return false }
        let calendar = Calendar.current
        let cutoff = calendar.date(byAdding: .day, value: -graceDays,
                                   to: calendar.startOfDay(for: download))!
        return calendar.startOfDay(for: first) < cutoff
    }
}

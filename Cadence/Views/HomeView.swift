import SwiftUI

/// The page for a mode: Home, the Day, or one of Home's cards opened. Shared by
/// the phone, which pushes them onto Home's navigation stack, and the Mac,
/// which shows them under its header.
struct ModePage: View {
    let state: AppState
    let mode: AppMode
    /// The page's title, for the phone's pages that scroll it away with
    /// their content. The Mac titles its pages in the window's bar instead.
    var header: AnyView? = nil

    var body: some View {
        switch mode {
        case .home: HomePage(state: state, header: header)
        case .day: DayView(state: state)
        case .habit: HabitView(state: state, header: header)
        case .sleep: SleepSummaryView(state: state, header: header)
        case .sessions: WindowSummaryView(state: state, kind: .sessions, days: 28)
        case .notes: NotesView(state: state)
        case .summary: SummaryView(state: state)
        }
    }
}

/// The Summary page, after the one in Apple's Fitness app: cards in one and
/// two columns — today so far with its habits, the habits' last twenty-eight
/// days, the last twenty-eight nights, the last twenty-eight days' sessions,
/// and the Summary of everything — each with its
/// figures on its face and a tap away from its own page. Every window rolls,
/// ending today, like the summaries: a Monday doesn't open on an empty week.
///
/// The cards draw from the same snapshot the widgets do, built here from the
/// stores as they stand, so a card and the widget it resembles never
/// disagree.
struct HomePage: View {
    let state: AppState
    /// Scrolls away with the cards.
    var header: AnyView? = nil

    /// Past this a wide Mac window centres the cards rather than stretching
    /// them: a fortnight of habit cells pulled across a whole screen stops
    /// reading as one.
    static let maxWidth: CGFloat = 640

    var body: some View {
        ScrollView {
            header
            // Periodic so today's figures creep forward, and the windows
            // roll over at midnight.
            TimelineView(.periodic(from: .now, by: 60)) { context in
                HomeCards(state: state, now: context.date)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: Self.maxWidth)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background.ignoresSafeArea())
    }
}


// MARK: - The cards

/// The page's cards — kept ScrollView-free so snapshots can render them.
struct HomeCards: View {
    let state: AppState
    let now: Date

    var body: some View {
        let snapshot = WidgetBridge.snapshot(
            statsStore: state.statsStore, habitStore: state.habitStore,
            sleepStore: state.sleepStore, sessionTypeStore: state.sessionTypeStore,
            active: state.activeSession, suggestion: nil, now: now)
        let statsByDay = statsByDay
        // A part switched off takes its card with it; Today stays, as the
        // day's own page.
        let features = state.preferences
        VStack(alignment: .leading, spacing: 12) {
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    TodayCard(state: state, snapshot: snapshot, now: now)
                        .gridCellColumns(2)
                }
                // Once there's more than a fortnight behind them, the cards
                // below hold back what's before it; this says why, and how to
                // see it.
                if let lockedBefore = state.historyLockedBefore(now: now) {
                    GridRow {
                        UnlockStrip(state: state, lockedBefore: lockedBefore)
                            .gridCellColumns(2)
                    }
                }
                // Four weeks of days a row needs the page's whole width.
                if features.habitsEnabled {
                    GridRow {
                        HabitsCard(state: state, snapshot: snapshot, now: now)
                            .gridCellColumns(2)
                    }
                }
                if features.sleepEnabled {
                    GridRow {
                        SleepCard(state: state, now: now)
                            .gridCellColumns(2)
                    }
                }
                if features.sessionsEnabled {
                    GridRow {
                        WindowCard(page: .sessions, days: 28,
                                   state: state, statsByDay: statsByDay, now: now)
                            .gridCellColumns(2)
                    }
                }
                // Notes belong to the day rather than to any one part, so
                // they stay whatever's switched off.
                GridRow {
                    NotesCard(state: state, now: now)
                        .gridCellColumns(2)
                }
                if features.sessionsEnabled {
                    GridRow {
                        AllTimeCard(state: state, statsByDay: statsByDay, now: now)
                            .gridCellColumns(2)
                    }
                }
            }
        }
    }

    /// Today's log lives on `today` until it saves, so it's read from there
    /// rather than from the history's copy.
    private var statsByDay: [String: DailyStats] {
        var days = state.statsByDay
        days[state.statsStore.today.date] = state.statsStore.today
        return days
    }
}

/// One card: its title in its colour with the way in beside it, then what it
/// has to say. The whole card is the button — a link pushed onto Home's stack
/// on the phone, a switch of page under the Mac's header.
private struct HomeCard<Content: View>: View {
    let state: AppState
    let page: AppMode
    let tint: Color
    var trailing: String? = nil
    @ViewBuilder let content: () -> Content
    @State private var isHovered = false

    var body: some View {
        #if os(iOS)
        if page.isTab {
            // A page with its own tab: over to it, rather than a copy of it
            // pushed over Home. The Day opens on today, whichever day it was
            // last left on.
            Button { state.showTab(page) } label: { face }
                .buttonStyle(.plain)
        } else {
            NavigationLink(value: PhoneRoute.page(page)) { face }
                .buttonStyle(.plain)
        }
        #else
        Button {
            state.showTab(page)
        } label: { face }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
        #endif
    }

    private var face: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(page.label)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isHovered ? Theme.textPrimary : Theme.textTertiary)
            }
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(isHovered ? Theme.chip : Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius))
    }
}

/// A card's headline figure, in the rounded face Fitness gives its numbers,
/// with what it is underneath.
private struct Figure: View {
    let value: String
    var tint: Color = Theme.textPrimary
    var caption: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let caption {
                Text(caption)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: Habits

/// The Habit Trail widget: the last twenty-eight days kept out of possible,
/// then each habit's four weeks in its own colour, the rightmost cell today,
/// and its streak closing the row — as the Habits page has them.
private struct HabitsCard: View {
    let state: AppState
    let snapshot: WidgetSnapshot
    let now: Date

    static let days = HabitView.dayCount

    var body: some View {
        let habits = snapshot.habits
        let locked = TrailingRows.row(days: Self.days, today: now)
            .lockedCount(before: state.historyLockedBefore(now: now))
        let kept = keptTicks(openDays: Self.days - locked)
        HomeCard(state: state, page: .habit, tint: Theme.typePurple, trailing: "\(Self.days) days") {
            if habits.isEmpty {
                Text("Add a habit from Habits ▸ Edit to see its last four weeks here.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
            } else {
                // Locked, out of the open fortnight's days alone.
                let possible = habits.count * (Self.days - locked)
                let column = streakWidth(for: habits)
                Figure(value: "\(Self.percent(kept, of: possible))%",
                       caption: "kept · \(kept) of \(possible)")
                // The icons in a column of their own, so one panel can stand
                // in for every habit's locked days at once.
                HStack(spacing: 6) {
                    VStack(spacing: Self.cellGap) {
                        ForEach(habits) { habit in
                            TypeIcon(symbol: habit.icon, size: 12)
                                .foregroundStyle(habit.color)
                                .frame(width: 14, height: 13)
                        }
                    }
                    VStack(spacing: Self.cellGap) {
                        ForEach(habits) { habit in
                            HStack(spacing: Self.cellGap) {
                                ForEach(Array(habit.trail.suffix(Self.days).enumerated()), id: \.offset) { _, kept in
                                    RoundedRectangle(cornerRadius: 1.5)
                                        .fill(kept ? habit.color : Theme.widgetCellEmpty)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 13)
                                }
                            }
                        }
                    }
                    .lockingLeading(locked, of: Self.days, gap: Self.cellGap,
                                    message: state.historyLockedBefore(now: now)
                                        .map(LockedDays.message(before:)) ?? "")
                    // Each habit's streak closing its row, in a column of
                    // its own so the locked panel only covers days.
                    VStack(spacing: Self.cellGap) {
                        ForEach(habits) { habit in
                            StreakChip(streak: habit.streak, color: habit.color, width: column,
                                       fontSize: 10, height: 13)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    /// The same across as down, so the cells read as a grid rather than as
    /// rows or columns.
    static let cellGap: CGFloat = 3

    /// A share as a whole percentage, the way the Habits page rounds it.
    static func percent(_ part: Int, of whole: Int) -> Int {
        whole == 0 ? 0 : Int((Double(part) / Double(whole) * 100).rounded())
    }

    /// Ticks across the open days of the four weeks — all of them, unless
    /// some are locked — today's included.
    private func keptTicks(openDays: Int) -> Int {
        snapshot.habits.reduce(0) { $0 + $1.trail.suffix(Self.days).suffix(openDays).filter { $0 }.count }
    }
}

// MARK: Today

/// The Today widget, a size up, in two even columns: today's hours as the
/// Today page's grid draws them — what's happened, what's running, and what's
/// still planned, dimmed — and beside it today's habits, each with its box
/// ticked or not. Opens Today.
private struct TodayCard: View {
    let state: AppState
    let snapshot: WidgetSnapshot
    let now: Date

    static let rowHeight: CGFloat = 22
    static let rowGap: CGFloat = 6

    var body: some View {
        let habits = state.preferences.habitsEnabled ? snapshot.habits : []
        let column = streakWidth(for: habits)
        HomeCard(state: state, page: .day, tint: Theme.accent,
                 trailing: now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())) {
            // Wide enough apart that the grid's last column and the habit
            // names read as two things, not one run of marks.
            HStack(alignment: .top, spacing: 36) {
                VStack(alignment: .leading, spacing: 10) {
                    if state.preferences.sessionsEnabled {
                        Figure(value: TimeFormatting.durationLabel(minutes: snapshot.today?.totalMinutes ?? 0),
                               caption: "Logged")
                    }
                    TodayGrid(state: state, now: now)
                        .frame(height: max(170, CGFloat(habits.count) * (Self.rowHeight + Self.rowGap)))
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if !habits.isEmpty {
                    VStack(alignment: .leading, spacing: Self.rowGap) {
                        Figure(value: "\(snapshot.habitsKeptToday)/\(habits.count)", caption: "Habits")
                            .padding(.bottom, 4)
                        ForEach(habits) { habit in
                            HStack(spacing: 8) {
                                TypeIcon(symbol: habit.icon, size: 13)
                                    .foregroundStyle(habit.color)
                                    .frame(width: 16)
                                Text(habit.name)
                                    .font(.system(size: 14))
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                HabitTick(isOn: habit.keptToday, color: habit.color, size: 18,
                                          outlined: false)
                                StreakChip(streak: habit.streak, color: habit.color, width: column,
                                           fontSize: 11, height: 18)
                            }
                            .frame(height: Self.rowHeight)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

/// Today's hours as the Today page's grid colours them, an hour a row of
/// five-minute cells, with the clock's cell ringed. The cells are spaced as
/// the habits card's are, across and down alike, which keeps them near square
/// at any width the card takes.
private struct TodayGrid: View {
    let state: AppState
    let now: Date

    var body: some View {
        GeometryReader { geo in
            let labelWidth: CGFloat = 18
            let gap = HabitsCard.cellGap
            let cells = 12
            let colors = DaySummary.gridColors(state: state, day: Calendar.current.startOfDay(for: now),
                                               stats: state.statsStore.today, isToday: true,
                                               cellsPerHour: cells, now: now,
                                               sleepColor: Theme.nightBright)
            let rowHeight = max(2, (geo.size.height - gap * 23) / 24)
            let nowCell = TimeFormatting.minutesFromMidnight(of: now) * cells / 60
            VStack(spacing: gap) {
                ForEach(0..<24, id: \.self) { hour in
                    HStack(spacing: 6) {
                        Text(Self.label(hour))
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.textTertiary)
                            .fixedSize()
                            .frame(width: labelWidth, height: rowHeight, alignment: .trailing)
                        HStack(spacing: gap) {
                            ForEach(0..<cells, id: \.self) { index in
                                let position = hour * cells + index
                                RoundedRectangle(cornerRadius: 1.5)
                                    .fill((position < colors.count ? colors[position] : nil) ?? Theme.cellEmpty)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: rowHeight)
                                    .nowRing(position == nowCell)
                            }
                        }
                    }
                }
            }
        }
    }

    /// Only the quarters of the day are written; the rows between are left
    /// to be counted.
    private static func label(_ hour: Int) -> String {
        switch hour {
        case 0: "12a"
        case 6: "6a"
        case 12: "12p"
        case 18: "6p"
        default: ""
        }
    }
}

// MARK: Sleep

/// Last night, and the four weeks of nights before it as bars, as the Sleep
/// page has them.
private struct SleepCard: View {
    let state: AppState
    let now: Date

    var body: some View {
        let nights = HomeSummary.nights(count: SleepSummaryView.nightCount,
                                        sleepStore: state.sleepStore, today: now)
        HomeCard(state: state, page: .sleep, tint: Theme.nightBright,
                 trailing: "\(SleepSummaryView.nightCount) nights") {
            Figure(value: nights.last?.minutes.map(TimeFormatting.durationLabel) ?? "—",
                   caption: "Last night")
            Spacer(minLength: 0)
            NightBars(nights: nights.map(\.minutes), gap: HabitsCard.cellGap)
                .lockingLeading(lockedCount(nights), of: nights.count, gap: HabitsCard.cellGap,
                                message: lockedMessage)
                .frame(height: 96)
        }
    }
}

extension SleepCard {
    /// The nights before the free fortnight, which a panel stands in for.
    fileprivate func lockedCount(_ nights: [HomeSummary.Night]) -> Int {
        guard let lockedBefore = state.historyLockedBefore(now: now) else { return 0 }
        return nights.filter { $0.date < lockedBefore }.count
    }

    fileprivate var lockedMessage: String {
        state.historyLockedBefore(now: now).map(LockedDays.message(before:)) ?? ""
    }
}

// MARK: The windows

/// The Sessions page's twenty-eight days: the daily average, over a bar a
/// day stacked in each type's colour.
private struct WindowCard: View {
    let page: AppMode
    let days: Int
    let state: AppState
    let statsByDay: [String: DailyStats]
    let now: Date

    var body: some View {
        let period = TrailingRows.row(days: days, today: now)
        let totals = HomeSummary.dayTotals(period: period, statsByDay: statsByDay,
                                           typeOrder: state.sessionTypeStore.orderedTypes.map(\.id),
                                           today: now)
        // Locked, the average is the open fortnight's.
        let lockedBefore = state.historyLockedBefore(now: now)
        let locked = period.lockedCount(before: lockedBefore)
        let open = period.opening(from: lockedBefore) ?? period
        HomeCard(state: state, page: page, tint: Theme.accent) {
            Figure(value: TimeFormatting.durationLabel(
                        minutes: HomeSummary.dailyAverage(Array(totals.suffix(open.days.count)),
                                                          period: open, today: now)),
                   caption: "A day")
            Spacer(minLength: 0)
            StackedDayBars(totals: totals,
                           color: { state.sessionTypeStore.displayConfig(for: $0)?.color
                                    ?? Theme.textSecondary })
                .lockingLeading(locked, of: totals.count, gap: totals.count > 20 ? 2 : 3,
                                message: lockedBefore.map(LockedDays.message(before:)) ?? "")
                .frame(height: 46)
        }
    }
}

// MARK: Notes

/// The newest notes, a few lines of each, and how many there are in all.
/// Opens the Notes page, which lists every one and searches them.
private struct NotesCard: View {
    let state: AppState
    let now: Date

    static let shown = 3

    var body: some View {
        // Only the open days' notes, before the unlock.
        let lockedBefore = state.historyLockedBefore(now: now)
        let days = NotesArchive.days(state: state).filter { day in lockedBefore.map { day.date >= $0 } ?? true }
        let count = days.reduce(0) { $0 + $1.notes.count }
        // Newest first: the days are, and within a day the last written is
        // the newest.
        let latest = Array(days.lazy.flatMap { day in
            // Keyed by day too: every night's note is "sleep" on its own.
            day.notes.reversed().map { (id: "\(day.key)|\($0.id)", day: day.date, note: $0) }
        }.prefix(Self.shown))
        HomeCard(state: state, page: .notes, tint: Theme.mood,
                 trailing: count == 1 ? "1 note" : "\(count) notes") {
            if latest.isEmpty {
                Text("Write a note from + — it lands here, with what you write about a session or a night.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(latest, id: \.id) { item in
                        line(item.note, day: item.day)
                    }
                }
            }
        }
    }

    private func line(_ note: DayNote, day: Date) -> some View {
        let kind: EntryKind = switch note.source {
        case .sleep: EntryKind(icon: "sun.max", name: "Wakeup", color: Theme.nightBright)
        case .entry(let entry): DaySummary.kind(of: entry, types: state.sessionTypeStore)
        }
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            TypeIcon(symbol: kind.icon, size: 13)
                .foregroundStyle(kind.color)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(NotesList.dayLabel(day, today: now))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Text(note.text)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: Summary

/// Everything on record: the time logged since the first day, and the types
/// it went to. Opens the Summary page, which steps through it a stretch at a
/// time.
private struct AllTimeCard: View {
    let state: AppState
    let statsByDay: [String: DailyStats]
    let now: Date

    var body: some View {
        // Locked, the card adds up the open fortnight rather than
        // everything on record, and says what unlocking would add.
        let lockedBefore = state.historyLockedBefore(now: now)
        let everything = AllTimeRows.row(from: state.firstRecordedDay, today: now)
        let period = everything.opening(from: lockedBefore) ?? everything
        let all = PeriodSummary.typeStats(period: period, statsByDay: statsByDay,
                                          averageOver: 1, today: now)
        let types = Array(all.prefix(4))
        let total = all.reduce(0) { $0 + $1.totalMinutes }
        HomeCard(state: state, page: .summary, tint: Theme.accent,
                 trailing: lockedBefore != nil
                    ? "Last \(HistoryWindow.days) days"
                    : "Since " + PeriodRows.rangeLabel(from: period.start, to: period.start, today: now)) {
            Group {
                Figure(value: "\(Self.hours(total))h", caption: "Logged over \(period.days.count) days")
                VStack(spacing: 8) {
                    ForEach(types) { stat in
                        if let config = state.sessionTypeStore.displayConfig(for: stat.id) {
                            HStack(spacing: 8) {
                                TypeIcon(symbol: config.icon, size: 14)
                                    .foregroundStyle(config.color)
                                    .frame(width: 16)
                                Text(config.name)
                                    .font(.system(size: 14))
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1)
                                    .frame(width: 76, alignment: .leading)
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 3).fill(Theme.cellEmpty)
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(config.color)
                                            .frame(width: geo.size.width * Double(stat.totalMinutes)
                                                   / Double(max(1, types.first?.totalMinutes ?? 1)))
                                    }
                                }
                                .frame(height: 10)
                                Text("\(Self.hours(stat.totalMinutes))h")
                                    .font(.system(size: 14, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.textPrimary)
                                    .frame(width: 52, alignment: .trailing)
                            }
                        }
                    }
                }
                .padding(.top, 2)
                if lockedBefore != nil {
                    Label("Unlock to see everything since \(UnlockCard.dayLabel(everything.start, today: now))",
                          systemImage: "lock.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.top, 4)
                }
            }
        }
    }

    /// Whole hours, with thousands grouped.
    private static func hours(_ minutes: Int) -> String {
        (minutes / 60).formatted(.number.grouping(.automatic))
    }
}

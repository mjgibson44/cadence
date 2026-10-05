import SwiftUI

/// The page for a mode: Home, the Day, or one Home's cards opened. Shared by
/// the phone, which pushes them onto Home's navigation stack, and the Mac,
/// which shows them under its header.
struct ModePage: View {
    let state: AppState
    let mode: AppMode

    var body: some View {
        switch mode {
        case .home: HomePage(state: state)
        case .day: DayView(state: state)
        case .habit: HabitView(state: state)
        case .sleep: SleepSummaryView(state: state)
        case .sevenDay: SummaryView(state: state, kind: .sevenDay, trailingDays: 7)
        case .fourteenDay: SummaryView(state: state, kind: .fourteenDay, trailingDays: 14)
        case .thirtyDay: SummaryView(state: state, kind: .thirtyDay, trailingDays: 30)
        case .allTime: SummaryView(state: state, kind: .allTime, trailingDays: nil)
        }
    }
}

/// The first page, after the Summary page of Apple's Fitness app: the day
/// written small over the title, then cards in one and two columns — the
/// habits' last seven days, last night's sleep, the last seven, fourteen and
/// thirty days, and everything — each with its figures on its face and a tap
/// away from its own page. Every window rolls, ending today, like the
/// summaries and the Day strip: a Monday doesn't open on an empty week.
///
/// The cards draw from the same snapshot the widgets do, built here from the
/// stores as they stand, so a card and the widget it resembles never
/// disagree.
struct HomePage: View {
    let state: AppState

    /// Past this a wide Mac window centres the cards rather than stretching
    /// them: a week of habit cells pulled across a whole screen stops reading
    /// as a week.
    static let maxWidth: CGFloat = 640

    var body: some View {
        ScrollView {
            // Periodic so today's figures creep forward, and the windows
            // roll over at midnight.
            TimelineView(.periodic(from: .now, by: 60)) { context in
                HomeCards(state: state, now: context.date)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .frame(maxWidth: Self.maxWidth)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background.ignoresSafeArea())
        #if os(macOS)
        // Where the phone's navigation bar puts them: Search and Settings as
        // one small glass pair in the corner, staying put as the cards scroll.
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 0) {
                CornerButton(symbol: "magnifyingglass", label: "Search") { state.activePanel = .search }
                CornerButton(symbol: "gearshape", label: "Settings") { state.activePanel = .settings }
            }
            .padding(.horizontal, 4)
            .glassPill()
            .padding(.top, 10)
            .padding(.trailing, 16)
        }
        #endif
    }
}

#if os(macOS)
/// One of Home's corner pair.
private struct CornerButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isHovered ? Theme.textPrimary : Theme.textPrimary.opacity(0.85))
                .frame(width: 40, height: 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}
#endif

#if os(iOS)
/// The phone's Home tab: the page, with Search and Settings as a pair in its
/// corner and the cards' pages pushed over it with a back button.
struct HomeView: View {
    @Bindable var state: AppState

    var body: some View {
        NavigationStack {
            HomePage(state: state)
                .phoneBottomBar(state)
                .toolbar {
                    // One group, so the 26 releases draw the two as a single
                    // small bar rather than two separate circles.
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button {
                            state.activePanel = .search
                        } label: {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(Theme.textPrimary)
                        }
                        .accessibilityLabel("Search")
                        Button {
                            state.activePanel = .settings
                        } label: {
                            Image(systemName: "gearshape")
                                .foregroundStyle(Theme.textPrimary)
                        }
                        .accessibilityLabel("Settings")
                    }
                }
                .navigationDestination(for: AppMode.self) { mode in
                    ModePage(state: state, mode: mode)
                        .background(Theme.background.ignoresSafeArea())
                        .navigationTitle(mode.label)
                        .navigationBarTitleDisplayMode(.inline)
                        .phoneBottomBar(state)
                }
        }
    }
}
#endif

// MARK: - The cards

/// The page's header and cards — kept ScrollView-free so snapshots can
/// render them.
struct HomeCards: View {
    let state: AppState
    let now: Date

    var body: some View {
        let snapshot = WidgetBridge.snapshot(
            statsStore: state.statsStore, habitStore: state.habitStore,
            sleepStore: state.sleepStore, sessionTypeStore: state.sessionTypeStore,
            active: state.activeSession, suggestion: nil, now: now)
        let statsByDay = statsByDay
        VStack(alignment: .leading, spacing: 12) {
            header
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    HabitsCard(state: state, snapshot: snapshot, now: now)
                        .gridCellColumns(2)
                }
                GridRow {
                    SleepCard(state: state, now: now)
                    SevenDayCard(state: state, snapshot: snapshot, now: now)
                }
                GridRow {
                    WindowCard(page: .fourteenDay, days: 14,
                               state: state, statsByDay: statsByDay, now: now)
                    WindowCard(page: .thirtyDay, days: 30,
                               state: state, statsByDay: statsByDay, now: now)
                }
                GridRow {
                    AllTimeCard(state: state, statsByDay: statsByDay, now: now)
                        .gridCellColumns(2)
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

    /// "MONDAY, OCTOBER 5" over the title, as Fitness heads its Summary.
    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(now.formatted(.dateTime.weekday(.wide).month(.wide).day()).uppercased())
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            Text("Home")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
        }
        .padding(.top, 4)
        .padding(.bottom, 4)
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
        NavigationLink(value: page) { face }
            .buttonStyle(.plain)
        #else
        Button { state.mode = page } label: { face }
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

/// The Habit Week widget at full width, over the last seven days rather than
/// the calendar week: the score so far, then each habit's days in its own
/// colour with its streak closing the row.
private struct HabitsCard: View {
    let state: AppState
    let snapshot: WidgetSnapshot
    let now: Date

    var body: some View {
        let habits = snapshot.habits
        let column = streakWidth(for: habits)
        HomeCard(state: state, page: .habit, tint: Theme.typePurple, trailing: "Last 7 days") {
            if habits.isEmpty {
                Text("Add a habit from + to see its week here.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Figure(value: "\(kept)/\(habits.count * 7)", caption: "kept")
                VStack(spacing: 7) {
                    weekdays(column: column)
                    ForEach(habits) { habit in
                        HStack(spacing: 0) {
                            HStack(spacing: 8) {
                                TypeIcon(symbol: habit.icon, size: 14)
                                    .foregroundStyle(habit.color)
                                    .frame(width: 16)
                                Text(habit.name)
                                    .font(.system(size: 14))
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(1)
                            }
                            .frame(width: Self.nameWidth, alignment: .leading)
                            HStack(spacing: 0) {
                                ForEach(Array(habit.kept.suffix(7).enumerated()), id: \.offset) { _, kept in
                                    RoundedRectangle(cornerRadius: Theme.radius)
                                        .fill(kept ? habit.color : Theme.widgetCellEmpty)
                                        .frame(width: 17, height: 17)
                                        .frame(maxWidth: .infinity)
                                }
                            }
                            StreakChip(streak: habit.streak, color: habit.color, width: column,
                                       fontSize: 12, height: 19)
                                .padding(.leading, 8)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private static let nameWidth: CGFloat = 116

    /// The weekday letters, laid out the way the cells they name are.
    private func weekdays(column: CGFloat) -> some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: Self.nameWidth, height: 1)
            HStack(spacing: 0) {
                ForEach(lastSevenDays(endingOn: now), id: \.self) { day in
                    let isToday = Calendar.current.isDate(day, inSameDayAs: now)
                    Text(day.formatted(.dateTime.weekday(.narrow)))
                        .font(.system(size: 11, weight: isToday ? .bold : .regular))
                        .foregroundStyle(isToday ? Theme.textPrimary : Theme.textTertiary)
                        .frame(maxWidth: .infinity)
                }
            }
            Color.clear.frame(width: column + 8, height: 1)
        }
    }

    /// Ticks across the seven days, today's included.
    private var kept: Int {
        snapshot.habits.reduce(0) { $0 + $1.kept.suffix(7).filter { $0 }.count }
    }
}

/// The last seven days, oldest first, ending on `now`'s.
private func lastSevenDays(endingOn now: Date) -> [Date] {
    let today = Calendar.current.startOfDay(for: now)
    return (0..<7).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: today) }
}

// MARK: Sleep

/// Last night, and the week of nights before it as bars.
private struct SleepCard: View {
    let state: AppState
    let now: Date

    var body: some View {
        let nights = HomeSummary.nights(count: 7, sleepStore: state.sleepStore, today: now)
        let average = HomeSummary.average(nights.map(\.minutes))
        HomeCard(state: state, page: .sleep, tint: Theme.nightBright) {
            Figure(value: nights.last?.minutes.map(TimeFormatting.durationLabel) ?? "—",
                   caption: "Last night")
            Spacer(minLength: 0)
            NightBars(nights: nights)
                .frame(height: 46)
            Text(average.map { "Avg \(TimeFormatting.durationLabel(minutes: $0))" } ?? "No nights yet")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
    }
}

/// A bar a night, as tall as the night was long, against ten hours. A night
/// with nothing logged keeps its place as a stub.
private struct NightBars: View {
    let nights: [HomeSummary.Night]
    private static let scaleMinutes = 10.0 * 60

    var body: some View {
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(nights) { night in
                    let fraction = min(1, Double(night.minutes ?? 0) / Self.scaleMinutes)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(night.minutes == nil ? Theme.cellEmpty : Theme.nightBright)
                        .frame(height: night.minutes == nil ? 4 : max(4, geo.size.height * fraction))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

// MARK: Seven days

/// The last seven days: what's been logged, over each day as a ribbon — the
/// Week widget, a size up.
private struct SevenDayCard: View {
    let state: AppState
    let snapshot: WidgetSnapshot
    let now: Date

    var body: some View {
        let keys = lastSevenDays(endingOn: now).map(DayKey.key(for:))
        let minutes = keys.compactMap { snapshot.day($0)?.totalMinutes }.reduce(0, +)
        HomeCard(state: state, page: .sevenDay, tint: Theme.accent) {
            Figure(value: TimeFormatting.durationLabel(minutes: minutes), caption: "Logged")
            Spacer(minLength: 0)
            VStack(spacing: 4) {
                ForEach(keys, id: \.self) { key in
                    HStack(spacing: 6) {
                        Text(DayKey.date(for: key)?.formatted(.dateTime.weekday(.narrow)) ?? "")
                            .font(.system(size: 10, weight: key == snapshot.todayKey ? .bold : .regular))
                            .foregroundStyle(key == snapshot.todayKey ? Theme.textPrimary : Theme.textTertiary)
                            .frame(width: 9)
                        DayRibbon(painter: DayPainter(snapshot: snapshot, key: key, now: now), height: 7)
                    }
                }
            }
        }
    }
}

// MARK: The windows

/// The last fourteen or thirty days: the daily average, over a bar a day
/// stacked in each type's colour.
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
        let sleep = HomeSummary.average(period.days.map { state.sleepStore.nightDuration(forDayKey: $0.key) })
        HomeCard(state: state, page: page, tint: Theme.accent) {
            Figure(value: TimeFormatting.durationLabel(
                        minutes: HomeSummary.dailyAverage(totals, period: period, today: now)),
                   caption: "A day")
            Spacer(minLength: 0)
            StackedDayBars(totals: totals, state: state)
                .frame(height: 46)
            Text(sleep.map { "Sleep \(TimeFormatting.durationLabel(minutes: $0))" } ?? "No nights yet")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        }
    }
}

/// A bar a day, as tall as the day's logged time against the period's
/// biggest day, stacked type by type in each type's own colour.
private struct StackedDayBars: View {
    let totals: [[(typeId: String, minutes: Int)]]
    let state: AppState

    var body: some View {
        let largest = max(1, totals.map { $0.reduce(0) { $0 + $1.minutes } }.max() ?? 1)
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: totals.count > 20 ? 2 : 3) {
                ForEach(Array(totals.enumerated()), id: \.offset) { _, day in
                    let sum = day.reduce(0) { $0 + $1.minutes }
                    VStack(spacing: 0) {
                        ForEach(Array(day.reversed().enumerated()), id: \.offset) { _, part in
                            Rectangle()
                                .fill(state.sessionTypeStore.displayConfig(for: part.typeId)?.color
                                      ?? Theme.textSecondary)
                                .frame(height: geo.size.height * Double(part.minutes) / Double(largest))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: sum == 0 ? 3 : nil)
                    .background(sum == 0 ? Theme.cellEmpty : .clear)
                    .clipShape(RoundedRectangle(cornerRadius: 2))
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

// MARK: All time

/// Everything on record: the time logged since the first day, and the types
/// it went to.
private struct AllTimeCard: View {
    let state: AppState
    let statsByDay: [String: DailyStats]
    let now: Date

    var body: some View {
        let period = AllTimeRows.row(from: state.firstRecordedDay, today: now)
        let all = PeriodSummary.typeStats(period: period, statsByDay: statsByDay,
                                          averageOver: 1, today: now)
        let types = Array(all.prefix(4))
        let total = all.reduce(0) { $0 + $1.totalMinutes }
        HomeCard(state: state, page: .allTime, tint: Theme.accent,
                 trailing: "Since " + PeriodRows.rangeLabel(from: period.start, to: period.start, today: now)) {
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
        }
    }

    /// Whole hours, with thousands grouped.
    private static func hours(_ minutes: Int) -> String {
        (minutes / 60).formatted(.number.grouping(.automatic))
    }
}

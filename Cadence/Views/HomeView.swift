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
        case .fourteenDay: SummaryView(state: state, kind: .fourteenDay, trailingDays: 14)
        case .thirtyDay: SummaryView(state: state, kind: .thirtyDay, trailingDays: 30)
        case .allTime: SummaryView(state: state, kind: .allTime, trailingDays: nil)
        }
    }
}

/// The Summary page, after the one in Apple's Fitness app: cards in one and
/// two columns — today so far with its habits, the habits' last fourteen
/// days, the last fortnight of nights, the last fourteen and thirty days, and
/// everything — each with its figures on its face and a tap away from its own
/// page. Every window rolls, ending today, like the summaries and the Day
/// strip: a Monday doesn't open on an empty week.
///
/// The cards draw from the same snapshot the widgets do, built here from the
/// stores as they stand, so a card and the widget it resembles never
/// disagree.
struct HomePage: View {
    let state: AppState

    /// Past this a wide Mac window centres the cards rather than stretching
    /// them: a fortnight of habit cells pulled across a whole screen stops
    /// reading as one.
    static let maxWidth: CGFloat = 640

    var body: some View {
        ScrollView {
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


#if os(iOS)
/// The phone's first page: Summary, titled in its bar with Search and
/// Settings in the corner, and the cards' pages — Today among them — pushed
/// over it with a back button.
struct HomeView: View {
    @Bindable var state: AppState

    var body: some View {
        NavigationStack(path: $state.path) {
            HomePage(state: state)
                .navigationTitle(AppMode.home.label)
                .navigationBarTitleDisplayMode(.inline)
                .phoneBottomBar(state)
                .phoneUtilityButtons(state)
                .phoneDestinations(state)
        }
    }
}
#endif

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
        VStack(alignment: .leading, spacing: 12) {
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    TodayCard(state: state, snapshot: snapshot, now: now)
                        .gridCellColumns(2)
                }
                GridRow {
                    HabitsCard(state: state, snapshot: snapshot, now: now)
                        .gridCellColumns(2)
                }
                GridRow {
                    SleepCard(state: state, now: now)
                        .gridCellColumns(2)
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
        if page == .day {
            // Opens on today, whichever day the page was last left on.
            Button { openToday() } label: { face }
                .buttonStyle(.plain)
        } else {
            NavigationLink(value: PhoneRoute.page(page)) { face }
                .buttonStyle(.plain)
        }
        #else
        Button {
            if page == .day { openToday() } else { state.mode = page }
        } label: { face }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
        #endif
    }

    private func openToday() {
        state.showDay(Date())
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

/// The Habit Trail widget at full width: the last fourteen days kept out of
/// possible, then each habit's fortnight in its own colour with its streak
/// closing the row.
private struct HabitsCard: View {
    let state: AppState
    let snapshot: WidgetSnapshot
    let now: Date

    static let days = 14

    var body: some View {
        let habits = snapshot.habits
        let column = streakWidth(for: habits)
        HomeCard(state: state, page: .habit, tint: Theme.typePurple, trailing: "Last 14 days") {
            if habits.isEmpty {
                Text("Add a habit from + to see its fortnight here.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Figure(value: "\(kept)/\(habits.count * Self.days)", caption: "kept")
                VStack(spacing: 7) {
                    weekdays(column: column)
                    ForEach(habits) { habit in
                        HStack(spacing: 0) {
                            TypeIcon(symbol: habit.icon, size: 14)
                                .foregroundStyle(habit.color)
                                .frame(width: Self.iconWidth, alignment: .leading)
                            HStack(spacing: Self.cellGap) {
                                ForEach(Array(habit.kept.suffix(Self.days).enumerated()), id: \.offset) { _, kept in
                                    RoundedRectangle(cornerRadius: Theme.radius)
                                        .fill(kept ? habit.color : Theme.widgetCellEmpty)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 16)
                                }
                            }
                            StreakChip(streak: habit.streak, color: habit.color, width: column,
                                       fontSize: 12, height: 18)
                                .padding(.leading, 8)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private static let iconWidth: CGFloat = 24
    private static let cellGap: CGFloat = 3

    /// The weekday letters, laid out the way the cells they name are.
    private func weekdays(column: CGFloat) -> some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: Self.iconWidth, height: 1)
            HStack(spacing: Self.cellGap) {
                ForEach(lastDays(Self.days, endingOn: now), id: \.self) { day in
                    let isToday = Calendar.current.isDate(day, inSameDayAs: now)
                    Text(day.formatted(.dateTime.weekday(.narrow)))
                        .font(.system(size: 10, weight: isToday ? .bold : .regular))
                        .foregroundStyle(isToday ? Theme.textPrimary : Theme.textTertiary)
                        .frame(maxWidth: .infinity)
                }
            }
            Color.clear.frame(width: column + 8, height: 1)
        }
    }

    /// Ticks across the fortnight, today's included.
    private var kept: Int {
        snapshot.habits.reduce(0) { $0 + $1.kept.suffix(Self.days).filter { $0 }.count }
    }
}

/// The last `count` days, oldest first, ending on `now`'s.
private func lastDays(_ count: Int, endingOn now: Date) -> [Date] {
    let today = Calendar.current.startOfDay(for: now)
    return (0..<count).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: today) }
}

// MARK: Today

/// The Today widget, a size up: what's been logged so far over the day as the
/// Today page's hour column draws it, and beside it today's habits, each
/// with its box ticked or not. Opens Today.
private struct TodayCard: View {
    let state: AppState
    let snapshot: WidgetSnapshot
    let now: Date

    static let rowHeight: CGFloat = 22
    static let rowGap: CGFloat = 6

    var body: some View {
        let habits = snapshot.habits
        let column = streakWidth(for: habits)
        HomeCard(state: state, page: .day, tint: Theme.accent,
                 trailing: now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Figure(value: TimeFormatting.durationLabel(minutes: snapshot.today?.totalMinutes ?? 0),
                           caption: "Logged")
                    HourColumn(painter: DayPainter(snapshot: snapshot, key: snapshot.todayKey, now: now),
                               cellsPerHour: 12, labelWidth: 18, labelSize: 9)
                        .frame(height: max(150, CGFloat(habits.count) * (Self.rowHeight + Self.rowGap)))
                }
                .frame(width: 150)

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
                                HabitTick(isOn: habit.keptToday, color: habit.color, size: 18)
                                StreakChip(streak: habit.streak, color: habit.color, width: column,
                                           fontSize: 11, height: 18)
                            }
                            .frame(height: Self.rowHeight)
                        }
                    }
                }
            }
        }
    }
}

// MARK: Sleep

/// Last night, and the fortnight of nights before it as bars, across the
/// page.
private struct SleepCard: View {
    let state: AppState
    let now: Date

    var body: some View {
        let nights = HomeSummary.nights(count: 14, sleepStore: state.sleepStore, today: now)
        let average = HomeSummary.average(nights.map(\.minutes))
        HomeCard(state: state, page: .sleep, tint: Theme.nightBright) {
            Figure(value: nights.last?.minutes.map(TimeFormatting.durationLabel) ?? "—",
                   caption: "Last night")
            Spacer(minLength: 0)
            NightBars(nights: nights)
                .frame(height: 64)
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
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(nights) { night in
                    let fraction = min(1, Double(night.minutes ?? 0) / Self.scaleMinutes)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(night.minutes == nil ? Theme.cellEmpty : Theme.nightBright)
                        .frame(height: night.minutes == nil ? 4 : max(4, geo.size.height * fraction))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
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

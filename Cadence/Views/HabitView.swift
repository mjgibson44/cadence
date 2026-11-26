import SwiftUI

/// The habits page: the last week's habits first, to tick off, then the last
/// twenty-eight days, as the Sleep page has its nights, and for them, top to
/// bottom — each part under a rule: how the habits went overall, the grid of
/// every habit's days, a graph of each day's ticks, and each habit's share of
/// the days it was kept. Edit, in the page's bar, adds and changes habits.
///
/// The grid is laid out as the habit widgets are: a row per habit — its icon
/// and name, its days as cells in its own colour, today's the last of them,
/// its streak. It only shows: habits are ticked off in the week's checklist
/// above it, or on the Day page.
struct HabitView: View {
    @Bindable var state: AppState

    static let maxWidth: CGFloat = 760
    static let dayCount = 28
    /// The page's side margin, the same as the Day, Sleep and Notes pages
    /// keep.
    static let gutter: CGFloat = 20

    var body: some View {
        let habits = state.habitStore.enabledHabits
        Group {
            if habits.isEmpty {
                VStack(spacing: 0) {
                    PageHeader()
                    Spacer(minLength: 0)
                    emptyState
                    Spacer(minLength: 0)
                }
            } else {
                ScrollView(.vertical) {
                    PageHeader()
                    // Periodic so the stretch rolls over at midnight.
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        content(habits: habits, now: context.date)
                    }
                    .padding(.vertical, 16)
                    // Past this a wide window centres the page rather than
                    // stretching the days across it.
                    .frame(maxWidth: Self.maxWidth)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }

    @ViewBuilder
    private func content(habits: [Habit], now: Date) -> some View {
        let period = TrailingRows.row(days: Self.dayCount, today: now)
        // Locked, the figures are the open fortnight's, and the grid and the
        // graph give the days before it to a panel saying why.
        let lockedBefore = state.historyLockedBefore(now: now)
        let stats = PeriodSummary.stats(period: period.opening(from: lockedBefore) ?? period,
                                        habitStore: state.habitStore,
                                        sleepStore: state.sleepStore, today: now)
        VStack(alignment: .leading, spacing: 0) {
            // Headed as every other part of the page is.
            Text("Last \(HabitWeekChecklist.dayCount) days")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, Self.gutter)
                .padding(.bottom, 12)

            HabitWeekChecklist(state: state, habits: habits,
                               days: TrailingRows.row(days: HabitWeekChecklist.dayCount, today: now).days)
                .padding(.horizontal, Self.gutter)

            rule

            Text("Last \(Self.dayCount) days")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, Self.gutter)
                .padding(.bottom, 2)

            Text(period.label)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, Self.gutter)
                .padding(.bottom, 14)

            if let lockedBefore {
                UnlockStrip(state: state, lockedBefore: lockedBefore)
                    .padding(.horizontal, Self.gutter)
                    .padding(.bottom, 20)
            }

            // The figures and the grid they sum are one part, so no rule
            // between them.
            HabitOverview(stats: stats)
                .padding(.horizontal, Self.gutter)
                .padding(.bottom, 20)

            HabitTrailGrid(state: state, habits: habits, days: period.days,
                           lockedBefore: lockedBefore)

            rule

            HabitKeptChart(state: state, habits: habits, period: period, now: now,
                           lockedBefore: lockedBefore)
                .padding(.horizontal, Self.gutter)

            rule

            HabitShares(habits: habits, stats: stats)
                .padding(.horizontal, Self.gutter)
        }
    }

    /// The line between two of the page's parts, with its own air either
    /// side.
    private var rule: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(height: 1)
            .padding(.horizontal, Self.gutter)
            .padding(.vertical, 24)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Text("No habits yet")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            Text("Add a habit to tick it off each day and keep its streak.")
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            ChipButton(label: "Add Habits", prominent: true, tint: Theme.typePurple) {
                state.openUtility(.habits)
            }
            .padding(.top, 6)
        }
        .padding(.horizontal, 24)
    }
}

/// How the stretch went: the share of the ticks there could have been, then
/// a day's worth on average.
private struct HabitOverview: View {
    let stats: PeriodStats

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            figure(stats.habitsPossible == 0 ? "—"
                   : "\(Int((Double(stats.habitsCompleted) / Double(stats.habitsPossible) * 100).rounded()))%",
                   "of possible")
            figure("\(PeriodSummary.averageLabel(stats.averageHabits))/\(stats.habitCount)", "a day")
        }
    }

    private func figure(_ value: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(caption)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
        }
    }
}

/// Each habit's share of the stretch: the days kept out of the days there
/// were, as a bar in its own colour, most kept first.
private struct HabitShares: View {
    let habits: [Habit]
    let stats: PeriodStats

    var body: some View {
        let rows = habits.compactMap { habit in
            stats.habits.first { $0.id == habit.id }.map { (habit: habit, stat: $0) }
        }
        .sorted { $0.stat.completed > $1.stat.completed }
        VStack(alignment: .leading, spacing: 12) {
            Text("By habit")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            ForEach(rows, id: \.habit.id) { row in
                HStack(spacing: 10) {
                    TypeIcon(symbol: row.habit.icon, size: 14)
                        .foregroundStyle(row.habit.color)
                        .frame(width: 18)
                    Text(row.habit.name)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .frame(width: 104, alignment: .leading)
                    GeometryReader { geo in
                        let share = row.stat.days.isEmpty ? 0
                            : Double(row.stat.completed) / Double(row.stat.days.count)
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.cellEmpty)
                            Capsule()
                                .fill(row.habit.color)
                                .frame(width: max(share > 0 ? 6 : 0, geo.size.width * share))
                        }
                    }
                    .frame(height: 10)
                    Text("\(row.stat.completed)/\(row.stat.days.count)")
                        .font(.system(size: 15, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                        .frame(width: 64, alignment: .trailing)
                }
            }
        }
    }
}

/// The last week's habits to tick off: a row per habit — its icon and name,
/// then a box a day, today's the last — under a row naming each day. A day
/// missed this week can be ticked here without going to it on the Day page.
struct HabitWeekChecklist: View {
    let state: AppState
    let habits: [Habit]
    /// Oldest first, ending today.
    let days: [DayRow]

    static let dayCount = 7
    static let boxGap: CGFloat = 6

    var body: some View {
        VStack(alignment: .leading, spacing: DayLayout.listRowGap) {
            HStack(spacing: DayLayout.iconGap) {
                Spacer(minLength: 0)
                HStack(spacing: Self.boxGap) {
                    ForEach(days) { day in
                        dayHeading(day)
                    }
                }
            }
            ForEach(habits) { habit in
                HStack(spacing: DayLayout.iconGap) {
                    TypeIcon(symbol: habit.icon, size: DayLayout.iconWidth)
                        .foregroundStyle(habit.color)
                        .frame(width: DayLayout.iconWidth)
                    Text(habit.name)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    HStack(spacing: Self.boxGap) {
                        ForEach(days) { day in
                            CheckBox(isOn: Binding(
                                get: { state.habitStore.isCompleted(habit.id, on: day.key) },
                                set: { state.habitStore.setCompleted($0, habitId: habit.id, on: day.key) }
                            ), tint: habit.color)
                            .accessibilityLabel("\(habit.name), \(day.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))")
                        }
                    }
                }
            }
        }
    }

    /// A day's initial over its date, today's in full ink.
    private func dayHeading(_ day: DayRow) -> some View {
        VStack(spacing: 1) {
            Text(day.weekdayLetter)
                .font(.system(size: 11, weight: .semibold))
            Text("\(day.dayNumber)")
                .font(.system(size: 13, weight: day.isToday ? .bold : .medium))
                .monospacedDigit()
        }
        .foregroundStyle(day.isToday ? Theme.textPrimary : Theme.textSecondary)
        .frame(width: DayLayout.habitBoxSize)
        .accessibilityHidden(true)
    }
}

/// The habits and their days: the names on the left, then a column a day —
/// today's the last, a cell like any other — sharing out whatever width is
/// left, then the streaks. The cells only show; habits are ticked off on the
/// Day page.
struct HabitTrailGrid: View {
    let state: AppState
    let habits: [Habit]
    /// Oldest first, ending today.
    let days: [DayRow]
    /// The free fortnight's first day, while the days before it are locked.
    var lockedBefore: Date? = nil

    /// Every row's height.
    static let cell: CGFloat = 24
    /// Between rows, and between the days where there's room: the same both
    /// ways, so the grid reads as even rather than as stripes.
    static let rowGap: CGFloat = 8
    static let nameWidth: CGFloat = 112

    var body: some View {
        let streaks = habits.map { state.habitStore.streak(for: $0.id) }
        HStack(alignment: .top, spacing: 10) {
            names
            // Sized to whatever the names and streaks leave, and the gap
            // between days fitted to it: a fixed gap 27 times over is wider
            // than a phone has room for, and pushed the grid, and the page
            // with it, out past the margins.
            GeometryReader { geo in
                let gap = Self.dayGap(width: geo.size.width, count: days.count)
                HStack(alignment: .top, spacing: gap) {
                    ForEach(days) { day in
                        VStack(spacing: Self.rowGap) {
                            ForEach(habits) { habit in
                                cell(habit, day)
                            }
                        }
                    }
                }
                .lockingLeading(days.filter { day in lockedBefore.map { day.date < $0 } ?? false }.count,
                                of: days.count, gap: gap,
                                message: lockedBefore.map(LockedDays.message(before:)) ?? "")
            }
            .frame(height: Self.height(rows: habits.count))
            .frame(maxWidth: .infinity)
            streakColumn(streaks)
        }
        .padding(.horizontal, HabitView.gutter)
    }

    /// The gap between days in a grid this wide: the rows' gap where the
    /// days have the room for it (a Mac window), and on a phone, where they
    /// don't, a share of each day's slot, so the cells keep most of it.
    static func dayGap(width: CGFloat, count: Int) -> CGFloat {
        guard count > 1 else { return rowGap }
        let slot = width / CGFloat(count)
        return min(rowGap, max(1, slot * 0.4))
    }

    /// The grid's height for this many habits.
    static func height(rows: Int) -> CGFloat {
        CGFloat(rows) * cell + CGFloat(max(0, rows - 1)) * rowGap
    }

    private var names: some View {
        VStack(alignment: .leading, spacing: Self.rowGap) {
            ForEach(habits) { habit in
                HStack(spacing: 8) {
                    TypeIcon(symbol: habit.icon, size: 15)
                        .foregroundStyle(habit.color)
                        .frame(width: 18)
                    Text(habit.name)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                .frame(height: Self.cell)
            }
        }
        .frame(width: Self.nameWidth, alignment: .leading)
    }

    private func cell(_ habit: Habit, _ day: DayRow) -> some View {
        let kept = state.habitStore.isCompleted(habit.id, on: day.key)
        return RoundedRectangle(cornerRadius: Theme.radius)
            .fill(kept ? habit.color : Theme.cellEmpty)
            .frame(maxWidth: .infinity)
            .frame(height: Self.cell)
            .accessibilityElement()
            .accessibilityLabel("\(habit.name), \(day.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))")
            .accessibilityValue(kept ? "Kept" : "Not kept")
    }

    private func streakColumn(_ streaks: [Int]) -> some View {
        let width = DayLayout.streakWidth(streaks: streaks)
        return VStack(spacing: Self.rowGap) {
            ForEach(Array(zip(habits, streaks)), id: \.0.id) { habit, streak in
                StreakChip(streak: streak, color: habit.color, width: width,
                           fontSize: 12, height: Self.cell)
            }
        }
    }
}

/// Adding, renaming, restyling, switching off and removing habits — the
/// habits' part of Settings, as a page of its own, reached from the Habits
/// page's Edit and from the habit checklist.
struct HabitEditorPage: View {
    @Bindable var state: AppState

    var body: some View {
        ScrollView {
            PageHeader()
            SettingsContent(state: state, tab: .habits)
        }
        .background(Theme.background)
    }
}

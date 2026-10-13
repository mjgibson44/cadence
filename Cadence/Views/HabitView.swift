import SwiftUI

/// The habits page: the last twenty-eight days, as the Sleep page has its
/// nights, and for them, top to bottom — each part under a rule: how the
/// habits went overall, the grid of every habit's days, a graph of each day's
/// ticks, and each habit's share of the days it was kept.
///
/// The grid is laid out as the habit widgets are: a row per habit — its icon
/// and name, its days as cells in its own colour, today's the last of them,
/// its streak. It only shows: habits are ticked off on the Day page.
struct HabitView: View {
    @Bindable var state: AppState

    static let maxWidth: CGFloat = 760
    static let dayCount = 28

    var body: some View {
        let habits = state.habitStore.enabledHabits
        Group {
            if habits.isEmpty {
                emptyState
            } else {
                ScrollView(.vertical) {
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
            Text(period.label)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 16)
                .padding(.bottom, 14)

            if let lockedBefore {
                UnlockStrip(state: state, lockedBefore: lockedBefore)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)
            }

            HabitOverview(stats: stats)
                .padding(.horizontal, 16)

            rule

            HabitTrailGrid(state: state, habits: habits, days: period.days,
                           lockedBefore: lockedBefore)

            rule

            HabitKeptChart(state: state, habits: habits, period: period, now: now,
                           lockedBefore: lockedBefore)
                .padding(.horizontal, 16)

            rule

            HabitShares(habits: habits, stats: stats)
                .padding(.horizontal, 16)
        }
    }

    /// The line between two of the page's parts, with its own air either
    /// side.
    private var rule: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(height: 1)
            .padding(.horizontal, 16)
            .padding(.vertical, 24)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Text("No habits yet")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            Text("Add habits in Settings to start tracking streaks.")
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
        }
    }
}

/// How the stretch went, as the summaries' Overall says it: the ticks out of
/// those there could have been, a day's worth on average, and the share.
private struct HabitOverview: View {
    let stats: PeriodStats

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            figure("\(stats.habitsCompleted)/\(stats.habitsPossible)", "kept")
            figure("\(PeriodSummary.averageLabel(stats.averageHabits))/\(stats.habitCount)", "a day")
            figure(stats.habitsPossible == 0 ? "—"
                   : "\(Int((Double(stats.habitsCompleted) / Double(stats.habitsPossible) * 100).rounded()))%",
                   "of possible")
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
    static let gap: CGFloat = 3
    static let rowGap: CGFloat = 8
    static let nameWidth: CGFloat = 112

    var body: some View {
        let streaks = habits.map { state.habitStore.streak(for: $0.id) }
        HStack(alignment: .top, spacing: 10) {
            names
            HStack(alignment: .top, spacing: Self.gap) {
                ForEach(days) { day in
                    VStack(spacing: Self.rowGap) {
                        ForEach(habits) { habit in
                            cell(habit, day)
                        }
                    }
                }
            }
            .lockingLeading(days.filter { day in lockedBefore.map { day.date < $0 } ?? false }.count,
                            of: days.count, gap: Self.gap,
                            message: lockedBefore.map(LockedDays.message(before:)) ?? "")
            .frame(maxWidth: .infinity)
            streakColumn(streaks)
        }
        .padding(.horizontal, 16)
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

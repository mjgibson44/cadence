import SwiftUI

/// The stretch of days the habits page covers.
enum HabitRange: String, CaseIterable, Identifiable {
    case fourteenDays = "14d"
    case thirtyDays = "30d"
    case allTime = "All"
    case custom = "Custom"

    var id: String { rawValue }
}

/// The habits page. A choice of stretch along the top — the last fourteen
/// days, thirty, everything, or dates of your own — and for it, top to
/// bottom: how the habits went overall, the grid of every habit's days, a
/// graph of each day's ticks, and each habit's share of the days it was kept.
///
/// The grid is laid out as the habit widgets are: a row per habit — its icon
/// and name, its days as cells in its own colour, its streak — and today,
/// when the stretch reaches it, set apart at the right as a full square to
/// tick. Tap any cell to tick or untick that day.
struct HabitView: View {
    @Bindable var state: AppState
    @State private var range: HabitRange = .fourteenDays
    @State private var customStart = Calendar.current.date(byAdding: .day, value: -6,
                                                           to: Calendar.current.startOfDay(for: Date()))!
    @State private var customEnd = Calendar.current.startOfDay(for: Date())

    static let maxWidth: CGFloat = 760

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
        let period = period(now: now)
        let stats = PeriodSummary.stats(period: period, habitStore: state.habitStore,
                                        sleepStore: state.sleepStore, today: now)
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 12) {
                rangePicker
                if range == .custom { customDates(now: now) }
                Text(period.label)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 16)

            HabitOverview(stats: stats)
                .padding(.horizontal, 16)

            HabitTrailGrid(state: state, habits: habits,
                           days: period.days.filter { $0.date <= Calendar.current.startOfDay(for: now) })

            HabitKeptChart(state: state, habits: habits, period: period, now: now)
                .padding(.horizontal, 16)

            HabitShares(habits: habits, stats: stats)
                .padding(.horizontal, 16)
        }
    }

    /// The four stretches, as one row of capsules.
    private var rangePicker: some View {
        HStack(spacing: 6) {
            ForEach(HabitRange.allCases) { option in
                Button {
                    range = option
                } label: {
                    Text(option.rawValue)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(range == option ? Theme.textPrimary : Theme.textSecondary)
                        .padding(.horizontal, 14)
                        .frame(height: Theme.controlHeight)
                        .background(Capsule().fill(range == option ? Theme.controlHover : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(range == option ? .isSelected : [])
            }
        }
    }

    /// From one past date to another.
    private func customDates(now: Date) -> some View {
        HStack(spacing: 8) {
            Text("From")
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
            DateChip(date: customStart) { picked in
                customStart = picked
                if customEnd < picked { customEnd = picked }
            }
            Text("to")
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
            DateChip(date: customEnd) { picked in
                customEnd = picked
                if customStart > picked { customStart = picked }
            }
        }
    }

    private func period(now: Date) -> PeriodRow {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        switch range {
        case .fourteenDays:
            return TrailingRows.row(days: 14, today: now)
        case .thirtyDays:
            return TrailingRows.row(days: 30, today: now)
        case .allTime:
            return AllTimeRows.row(from: state.habitStore.earliestCompletionDate, today: now)
        case .custom:
            let start = min(calendar.startOfDay(for: customStart), today)
            let end = max(start, min(calendar.startOfDay(for: customEnd), today))
            let count = (calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1
            return PeriodRows.row(start: start, dayCount: count,
                                  label: PeriodRows.rangeLabel(from: start, to: end, today: today),
                                  isCurrent: end == today, today: now)
        }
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

/// The habits and their days: the names fixed on the left, then the days
/// behind today as narrow cells — as many as the width holds, as the 14- and
/// 30-day pages draw them — scrolling back to the first one on record; then,
/// set apart and fixed, today as a full square to tick; then the streaks.
struct HabitTrailGrid: View {
    let state: AppState
    let habits: [Habit]
    /// Oldest first, ending today.
    let days: [DayRow]
    /// Snapshots render nothing inside a ScrollView, so they turn it off and
    /// take the days laid out flat.
    var scrolls = true

    /// Today's square, and every row's height.
    static let cell: CGFloat = 24
    /// A past day's width: narrow, so a phone shows weeks of them at once.
    static let pastWidth: CGFloat = 8
    static let gap: CGFloat = 3
    static let rowGap: CGFloat = 8
    static let nameWidth: CGFloat = 112

    var body: some View {
        let streaks = habits.map { state.habitStore.streak(for: $0.id) }
        // Today stands apart only when the stretch reaches it.
        let today = days.last?.isToday == true ? days.last : nil
        let past = today == nil ? days : Array(days.dropLast())
        HStack(alignment: .top, spacing: 10) {
            names
            Group {
                if scrolls {
                    ScrollView(.horizontal, showsIndicators: false) { columns(past, width: Self.pastWidth) }
                        // The most recent days are the ones you came for.
                        .defaultScrollAnchor(.trailing)
                } else {
                    columns(past, width: Self.pastWidth)
                }
            }
            if let today {
                columns([today], width: Self.cell)
                    .padding(.leading, 8)
            }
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

    /// A column a day, a cell for each habit.
    private func columns(_ days: [DayRow], width: CGFloat) -> some View {
        LazyHStack(alignment: .top, spacing: Self.gap) {
            ForEach(days) { day in
                VStack(spacing: Self.rowGap) {
                    ForEach(habits) { habit in
                        cell(habit, day, width: width)
                    }
                }
                .id(day.key)
            }
        }
    }

    private func cell(_ habit: Habit, _ day: DayRow, width: CGFloat) -> some View {
        let kept = state.habitStore.isCompleted(habit.id, on: day.key)
        return Button {
            state.habitStore.setCompleted(!kept, habitId: habit.id, on: day.key)
        } label: {
            RoundedRectangle(cornerRadius: Theme.radius)
                .fill(kept ? habit.color : Theme.cellEmpty)
                .frame(width: width, height: Self.cell)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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

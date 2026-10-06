import SwiftUI

/// The habits page, laid out as the habit widgets are: a row per habit — its
/// icon and name, then its days as cells in its own colour, then its streak —
/// with the days running sideways back to the first one on record. It opens
/// on today, at the right; scroll left for the past. Tap a cell to tick or
/// untick that day.
struct HabitView: View {
    @Bindable var state: AppState

    static let maxWidth: CGFloat = 760

    var body: some View {
        let habits = state.habitStore.enabledHabits
        Group {
            if habits.isEmpty {
                emptyState
            } else {
                ScrollView(.vertical) {
                    HabitTrailGrid(state: state, habits: habits,
                                   days: DayRows.rows(from: state.habitStore.earliestCompletionDate))
                        .padding(.vertical, 16)
                        // Past this a wide window centres the grid rather
                        // than stretching the days across it.
                        .frame(maxWidth: Self.maxWidth)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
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
        let past = Array(days.dropLast())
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
            if let today = days.last {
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

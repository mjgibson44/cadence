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

/// The habits and their days: the names fixed on the left, the streaks fixed
/// on the right, and between them the days, which scroll sideways together
/// with the dates over them.
struct HabitTrailGrid: View {
    let state: AppState
    let habits: [Habit]
    /// Oldest first, ending today.
    let days: [DayRow]
    /// Snapshots render nothing inside a ScrollView, so they turn it off and
    /// take the days laid out flat.
    var scrolls = true

    static let cell: CGFloat = 24
    static let gap: CGFloat = 4
    static let rowGap: CGFloat = 8
    static let headerHeight: CGFloat = 34
    static let nameWidth: CGFloat = 112

    var body: some View {
        let streaks = habits.map { state.habitStore.streak(for: $0.id) }
        HStack(alignment: .top, spacing: 10) {
            names
            Group {
                if scrolls {
                    ScrollView(.horizontal, showsIndicators: false) { dayColumns }
                        // Today is the day you came for.
                        .defaultScrollAnchor(.trailing)
                } else {
                    dayColumns
                }
            }
            streakColumn(streaks)
        }
        .padding(.horizontal, 16)
    }

    private var names: some View {
        VStack(alignment: .leading, spacing: Self.rowGap) {
            Color.clear.frame(height: Self.headerHeight)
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

    /// A column a day: its date at the top, then a cell for each habit.
    private var dayColumns: some View {
        LazyHStack(alignment: .top, spacing: Self.gap) {
            ForEach(days) { day in
                VStack(spacing: Self.rowGap) {
                    dateHeader(day)
                    ForEach(habits) { habit in
                        cell(habit, day)
                    }
                }
                .id(day.key)
            }
        }
    }

    /// The weekday's letter — or the month's name where one starts, so the
    /// row says where it is — over the date. Today is picked out.
    private func dateHeader(_ day: DayRow) -> some View {
        VStack(spacing: 2) {
            Text(day.isFirstOfMonth ? day.monthLabel.capitalized : day.weekdayLetter)
                .font(.system(size: 10, weight: day.isFirstOfMonth ? .bold : .regular))
                .foregroundStyle(day.isFirstOfMonth ? Theme.textSecondary : Theme.textTertiary)
                .fixedSize()
            Text("\(day.dayNumber)")
                .font(.system(size: 12, weight: day.isToday ? .bold : .medium))
                .monospacedDigit()
                .foregroundStyle(day.isToday ? Theme.textPrimary : Theme.textSecondary)
        }
        .frame(width: Self.cell, height: Self.headerHeight)
    }

    private func cell(_ habit: Habit, _ day: DayRow) -> some View {
        let kept = state.habitStore.isCompleted(habit.id, on: day.key)
        return Button {
            state.habitStore.setCompleted(!kept, habitId: habit.id, on: day.key)
        } label: {
            RoundedRectangle(cornerRadius: Theme.radius)
                .fill(kept ? habit.color : Theme.cellEmpty)
                .frame(width: Self.cell, height: Self.cell)
                .overlay {
                    if day.isToday && !kept {
                        RoundedRectangle(cornerRadius: Theme.radius)
                            .strokeBorder(Theme.textPrimary.opacity(0.35), lineWidth: 1.5)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(habit.name), \(day.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))")
        .accessibilityValue(kept ? "Kept" : "Not kept")
    }

    private func streakColumn(_ streaks: [Int]) -> some View {
        let width = DayLayout.streakWidth(streaks: streaks)
        return VStack(spacing: Self.rowGap) {
            Text("Streak")
                .font(.system(size: 10))
                .foregroundStyle(Theme.textTertiary)
                .frame(height: Self.headerHeight, alignment: .bottom)
            ForEach(Array(zip(habits, streaks)), id: \.0.id) { habit, streak in
                StreakChip(streak: streak, color: habit.color, width: width,
                           fontSize: 12, height: Self.cell)
            }
        }
    }
}

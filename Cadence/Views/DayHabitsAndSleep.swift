import SwiftUI

/// One day's habits, each with the box that ticks it off and the streak it
/// stands at. The Day page's Habits tab, and the top of the Habits page as
/// Today's Habits.
struct DayHabitList: View {
    let state: AppState
    let day: Date

    var body: some View {
        let habits = state.habitStore.enabledHabits
        if habits.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("No habits yet.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textSecondary)
                ChipButton(label: "Add Habits", prominent: true, tint: Theme.typePurple) {
                    state.openUtility(.habits)
                }
            }
        } else {
            // Read once for the whole list: the chips size to the longest
            // of them, and every row would otherwise count its own again.
            let streaks = habits.map { state.habitStore.streak(for: $0.id, asOf: day) }
            let streakWidth = DayLayout.streakWidth(streaks: streaks)
            VStack(alignment: .leading, spacing: DayLayout.listRowGap) {
                ForEach(Array(zip(habits, streaks)), id: \.0.id) { habit, streak in
                    habitRow(habit, streak: streak, streakWidth: streakWidth)
                }
            }
        }
    }

    /// One habit on this day: the box that ticks it off, and the streak it
    /// stands at — in its own colour, dim at zero, like the Habit page's. The
    /// chip takes the column's width rather than its own, so one habit's
    /// two-digit run doesn't push that row's checkbox out of line.
    private func habitRow(_ habit: Habit, streak: Int, streakWidth: CGFloat) -> some View {
        let dayKey = DayRows.key(for: day)
        return HStack(spacing: DayLayout.iconGap) {
            TypeIcon(symbol: habit.icon, size: DayLayout.iconWidth)
                .foregroundStyle(habit.color)
                .frame(width: DayLayout.iconWidth)
            Text(habit.name)
                .font(.system(size: 15))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 12)
            CheckBox(isOn: Binding(
                get: { state.habitStore.isCompleted(habit.id, on: dayKey) },
                set: { state.habitStore.setCompleted($0, habitId: habit.id, on: dayKey) }
            ), tint: habit.color)
            Text("\(streak)")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(streak > 0 ? Theme.onFill : Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: streakWidth, height: DayLayout.habitBoxSize)
                .background(streak > 0 ? habit.color : Theme.chip)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
    }
}

/// The Day page's Sleep section: the night that ended on the day's morning,
/// as one row of the Sleep page — the night on the evening-to-noon axis and
/// how long it was. Tapping it opens the entry for that morning. A night not
/// logged yet is added from the section's heading.
struct DayNightRow: View {
    let state: AppState
    let day: Date

    var body: some View {
        let night = HomeSummary.nights(count: 1, sleepStore: state.sleepStore, today: day).last
        Button {
            state.openSleepEntry(for: day)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    NightAxisLabels()
                    Color.clear.frame(width: SleepSummaryView.hoursWidth, height: 1)
                }
                HStack(spacing: 12) {
                    if let night {
                        NightTrack(night: night)
                            .frame(height: 14)
                    }
                    Text(night?.minutes.map(TimeFormatting.durationLabel) ?? "—")
                        .font(.system(size: 15, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(night?.minutes == nil ? Theme.textTertiary : Theme.textPrimary)
                        .frame(width: SleepSummaryView.hoursWidth, alignment: .trailing)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Edit this night")
        .accessibilityLabel("Sleep, " + (night?.minutes.map(TimeFormatting.durationLabel) ?? "not logged"))
    }
}

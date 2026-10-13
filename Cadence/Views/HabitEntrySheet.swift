import SwiftUI

/// The full-screen habit checklist: pick a date, tick habits off. Every tick
/// saves immediately, so there is no Save/Cancel — the X closes it.
struct HabitEntrySheet: View {
    @Bindable var state: AppState
    @State private var date = Date()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Habit Entry")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .scalableTitle()
                DateChip(date: date) { date = $0 }
                Spacer(minLength: 8)
                IconButton(symbol: "xmark", size: 20, box: 30) {
                    state.activePanel = nil
                }
                // Cancels the hover box's slack so the X stays on the gutter.
                .padding(.trailing, -5)
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 20)
            .sheetContentWidth()

            Rectangle().fill(Theme.divider).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    HabitChecklist(state: state, date: date)
                    // The list is only what's already there: the way to
                    // change it is right under it.
                    ChipButton(label: state.habitStore.enabledHabits.isEmpty
                                   ? "Add Habits" : "Edit or Add Habits") {
                        state.activePanel = nil
                        state.openUtility(.habits)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 24)
                .sheetContentWidth()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }
}

/// The checklist rows — kept ScrollView-free so snapshots can render them.
struct HabitChecklist: View {
    let state: AppState
    let date: Date

    private var dateKey: String { DayRows.key(for: date) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if state.habitStore.enabledHabits.isEmpty {
                Text("No habits yet.")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.textSecondary)
            }
            ForEach(state.habitStore.enabledHabits) { habit in
                habitRow(habit)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func habitRow(_ habit: Habit) -> some View {
        let completed = state.habitStore.isCompleted(habit.id, on: dateKey)
        return HStack(spacing: 10) {
            TypeIcon(symbol: habit.icon, size: 15)
                .foregroundStyle(habit.color)
            Text(habit.name)
                .font(.system(size: 16))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text("\(state.habitStore.streak(for: habit.id, asOf: date))")
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
            CheckBox(isOn: Binding(
                get: { completed },
                set: { state.habitStore.setCompleted($0, habitId: habit.id, on: dateKey) }
            ), tint: habit.color)
        }
    }
}

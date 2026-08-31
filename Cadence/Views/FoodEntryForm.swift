import SwiftUI

/// The meal form: which meal it was, what was in it (a search that builds the
/// list, not a wall of chips), how it sat before and after, and room for a
/// note. Same shape as `SessionReflectionForm` — extracted from the sheet the
/// same way so snapshots can render it, since ScrollView contents don't draw
/// under ImageRenderer.
struct FoodEntryForm: View {
    let tint: Color
    /// Shown while the meal is being written now — a meal from earlier in the
    /// day files at whatever time this is set to. Hidden when reopening an
    /// existing entry, whose time is already on the record.
    var showsTime: Bool = false
    @Binding var time: Date
    @Binding var meal: String?
    @Binding var ingredients: Set<String>
    @Binding var before: Set<String>
    @Binding var after: Set<String>
    @Binding var notes: String

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Spacer(minLength: 0)
            mealQuestion
            if showsTime {
                timeQuestion
            }
            ingredientsQuestion
            question("How did you feel before?", options: FoodLog.beforeOptions,
                     vocabularyKey: "foodBefore", placeholder: "Add a feeling…", selection: $before)
            question("And after?", options: FoodLog.afterOptions,
                     vocabularyKey: "foodAfter", placeholder: "Add a feeling…", selection: $after)
            notesQuestion
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.vertical, 24)
    }

    /// When it was eaten: now by default, earlier if it's being backfilled.
    private var timeQuestion: some View {
        VStack(alignment: .leading, spacing: 12) {
            questionLabel("When?")
            HStack(spacing: 8) {
                TypeIcon(symbol: "clock", size: 14)
                    .foregroundStyle(Theme.textPrimary)
                DatePicker("", selection: $time, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    #if os(macOS)
                    .datePickerStyle(.field)
                    #else
                    .datePickerStyle(.compact)
                    #endif
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.chip)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
    }

    /// Which meal it was: one chip at a time, and tapping the chosen one
    /// clears it — the same way the reflection form treats mood.
    private var mealQuestion: some View {
        VStack(alignment: .leading, spacing: 12) {
            questionLabel("Which meal?")
            FlowLayout(spacing: 10) {
                ForEach(FoodLog.mealOptions, id: \.self) { option in
                    chip(isOn: meal == option) {
                        meal = meal == option ? nil : option
                    } content: {
                        Text(option)
                            .font(.system(size: 16, weight: .semibold))
                    }
                }
            }
        }
    }

    private var ingredientsQuestion: some View {
        VStack(alignment: .leading, spacing: 12) {
            questionLabel("What did you eat?")
            MultiSelectSearchField(
                placeholder: "Add a food…",
                options: FoodLog.ingredientOptions,
                vocabularyKey: "ingredients",
                tint: tint,
                selection: $ingredients
            )
        }
    }

    private func question(_ label: String, options: [String], vocabularyKey: String,
                          placeholder: String, selection: Binding<Set<String>>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            questionLabel(label)
            MultiSelectSearchField(
                placeholder: placeholder,
                options: options,
                vocabularyKey: vocabularyKey,
                tint: tint,
                selection: selection
            )
        }
    }

    private var notesQuestion: some View {
        VStack(alignment: .leading, spacing: 12) {
            questionLabel("Add some thoughts")
            ZStack(alignment: .topLeading) {
                TextEditor(text: $notes)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.textPrimary)
                    .scrollContentBackground(.hidden)
                    .frame(height: 110)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                if notes.isEmpty {
                    Text("Enter thoughts here")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 14)
                        // The real field is underneath and must stay hittable.
                        .allowsHitTesting(false)
                }
            }
            .background(Theme.chip.opacity(0.7))
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
    }

    private func questionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 17))
            .foregroundStyle(Theme.textSecondary)
    }

    private func chip<Content: View>(
        isOn: Bool,
        action: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Button(action: action) {
            content()
                .foregroundStyle(isOn ? Theme.onFill : Theme.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(isOn ? tint : Theme.chip)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
    }
}

import SwiftUI

/// The meal form: what was in it, how it sat before and after, and room for a
/// note. Same shape as `SessionReflectionForm` — extracted from the sheet the
/// same way so snapshots can render it, since ScrollView contents don't draw
/// under ImageRenderer.
struct FoodEntryForm: View {
    let tint: Color
    @Binding var meal: String?
    @Binding var ingredients: Set<String>
    @Binding var before: Set<String>
    @Binding var after: Set<String>
    @Binding var notes: String

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Spacer(minLength: 0)
            mealQuestion
            ingredientsQuestion
            question("How did you feel before?", options: FoodLog.beforeOptions, selection: $before)
            question("And after?", options: FoodLog.afterOptions, selection: $after)
            notesQuestion
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.vertical, 24)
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

    /// One block per category, each headed by its name. The categories are
    /// spaced closer to each other than the form's questions are, so they read
    /// as one question with sections rather than seven questions in a row.
    private var ingredientsQuestion: some View {
        VStack(alignment: .leading, spacing: 16) {
            questionLabel("What was in it?")
            ForEach(FoodLog.ingredientCategories) { category in
                VStack(alignment: .leading, spacing: 10) {
                    Text(category.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                    chips(options: category.items, selection: $ingredients)
                }
            }
        }
    }

    private func question(_ label: String, options: [String], selection: Binding<Set<String>>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            questionLabel(label)
            chips(options: options, selection: selection)
        }
    }

    private func chips(options: [String], selection: Binding<Set<String>>) -> some View {
        FlowLayout(spacing: 10) {
            ForEach(options, id: \.self) { option in
                chip(isOn: selection.wrappedValue.contains(option)) {
                    if selection.wrappedValue.contains(option) {
                        selection.wrappedValue.remove(option)
                    } else {
                        selection.wrappedValue.insert(option)
                    }
                } content: {
                    Text(option)
                        .font(.system(size: 16, weight: .semibold))
                }
            }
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

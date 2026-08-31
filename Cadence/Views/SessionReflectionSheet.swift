import SwiftUI

/// The full-screen prompt that follows a finished session: what it was and
/// how long it ran, an overall mood, any number of feelings, and room for a
/// note. Skip leaves the session logged with nothing attached.
struct SessionReflectionSheet: View {
    let state: AppState
    let pending: PendingReflection

    @State private var mood: SessionMood?
    @State private var feelings: Set<String> = []
    @State private var health: Set<String> = []
    @State private var notes = ""
    // The meal answers. Unused by the regular form, and vice versa — the two
    // forms share this sheet's chrome and save path, not their questions.
    @State private var meal: String?
    @State private var ingredients: Set<String> = []
    @State private var before: Set<String> = []
    @State private var after: Set<String> = []
    /// When a fresh meal happened — now by default, editable so a meal from
    /// earlier in the day still files at the time it was eaten.
    @State private var entryTime: Date
    /// The Delete Entry press, waiting on its confirmation.
    @State private var isConfirmingDelete = false

    init(state: AppState, pending: PendingReflection) {
        self.state = state
        self.pending = pending
        _mood = State(initialValue: pending.initialReflection?.mood)
        _feelings = State(initialValue: Set(pending.initialReflection?.feelings ?? []))
        _health = State(initialValue: Set(pending.initialReflection?.health ?? []))
        _notes = State(initialValue: pending.initialReflection?.notes ?? "")
        let food = pending.initialReflection?.food
        _meal = State(initialValue: food?.meal)
        _ingredients = State(initialValue: Set(food?.ingredients ?? []))
        _before = State(initialValue: Set(food?.before ?? []))
        _after = State(initialValue: Set(food?.after ?? []))
        _entryTime = State(initialValue: pending.startDate)
    }

    private var isFood: Bool { pending.kind == .food }

    private var config: SessionTypeConfig? {
        state.sessionTypeStore.displayConfig(for: pending.typeId)
    }

    private var tint: Color { config?.color ?? Theme.accent }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 24)
                .padding(.top, 20)
                .padding(.bottom, 20)
                .sheetContentWidth()

            Rectangle().fill(Theme.divider).frame(height: 1)

            // Centered like the mockup on a roomy window, scrollable when the
            // questions and the keyboard together outgrow the screen.
            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: 0) {
                        Group {
                            if isFood {
                                FoodEntryForm(
                                    tint: tint,
                                    showsTime: pending.source == .newEntry,
                                    time: $entryTime,
                                    meal: $meal,
                                    ingredients: $ingredients,
                                    before: $before,
                                    after: $after,
                                    notes: $notes
                                )
                            } else {
                                SessionReflectionForm(
                                    tint: tint,
                                    mood: $mood,
                                    feelings: $feelings,
                                    health: $health,
                                    notes: $notes
                                )
                            }
                        }
                        // Only an entry that already exists can be deleted —
                        // the post-session prompt and a fresh form have
                        // nothing logged behind them to remove.
                        if pending.source == .summaryEdit {
                            deleteButton
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 24)
                                .padding(.bottom, 24)
                        }
                    }
                    .frame(minHeight: geo.size.height)
                    .sheetContentWidth()
                }
            }
        }
        .background(Theme.background)
        .alert("Delete this entry?", isPresented: $isConfirmingDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { state.deleteReflectionEntry() }
        } message: {
            Text("This can’t be undone.")
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SheetFooter(
                primaryLabel: "Save",
                // "Skip" only makes sense against a session that was logged
                // regardless; walking away from an entry you opened yourself
                // cancels it.
                cancelLabel: pending.source == .completedSession ? "Skip" : "Cancel",
                tint: tint,
                onCancel: { state.dismissReflection() },
                // A fresh meal files at whatever time its form says; every
                // other entry keeps the moment it was opened for.
                onPrimary: {
                    state.saveReflection(
                        answers,
                        at: isFood && pending.source == .newEntry ? entryTime : nil
                    )
                }
            )
        }
    }

    /// What the open form is holding. Answers are written back in the order
    /// the options are defined, so a meal or a session reads the same way
    /// every time it's shown, whatever order the user picked them in.
    private var answers: SessionReflection {
        guard isFood else {
            return SessionReflection(
                mood: mood,
                feelings: Self.ordered(feelings, canonical: SessionReflection.feelingOptions),
                health: Self.ordered(health, canonical: SessionReflection.healthOptions),
                notes: notes
            )
        }
        return SessionReflection(
            notes: notes,
            food: FoodLog(
                meal: meal,
                ingredients: Self.ordered(ingredients, canonical: FoodLog.ingredientOptions),
                before: Self.ordered(before, canonical: FoodLog.beforeOptions),
                after: Self.ordered(after, canonical: FoodLog.afterOptions)
            )
        )
    }

    /// Known options in their canonical order, then anything the search
    /// fields let the user type in, alphabetically — never dropped.
    static func ordered(_ selection: Set<String>, canonical: [String]) -> [String] {
        canonical.filter { selection.contains($0) } + selection.subtracting(canonical).sorted()
    }

    /// The red door out: deletes the logged entry this form is editing,
    /// behind a confirmation.
    private var deleteButton: some View {
        Button {
            isConfirmingDelete = true
        } label: {
            Text("Delete Entry")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.onFill)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Theme.statusBad)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
        .help("Delete this entry")
    }

    // MARK: - Header

    private var header: some View {
        // On a narrow window the type chip and the time range don't share a
        // line comfortably; the range drops below rather than truncating.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                headline
                Spacer(minLength: 8)
                timeRange
            }
            VStack(alignment: .leading, spacing: 8) {
                headline
                timeRange
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A session says what it was and how long it ran. A standalone entry has
    /// neither, so it says what it is instead.
    @ViewBuilder
    private var headline: some View {
        if pending.isNote {
            Text(isFood ? "Food Entry" : "Mood Entry")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
        } else {
            typeChip
        }
    }

    private var typeChip: some View {
        HStack(spacing: 9) {
            TypeIcon(symbol: config?.icon ?? "clock", size: 17)
            Text(config?.name ?? pending.typeId.capitalized)
                .font(.system(size: 18, weight: .semibold))
            Text(TimeFormatting.shortDuration(pending.durationSeconds))
                .font(.system(size: 18))
        }
        .foregroundStyle(Theme.onFill)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(tint)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }

    private var timeRange: some View {
        // A note happened at an instant, so a range of it to itself would read
        // as "3:20-3:20pm".
        Text(pending.isNote
             ? TimeFormatting.clockLabel(minutesFromMidnight: TimeFormatting.minutesFromMidnight(of: pending.startDate))
             : Self.rangeLabel(from: pending.startDate, to: pending.endDate))
            .font(.system(size: 18))
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
    }

    /// "9:00-9:15am" — the am/pm is stated once when both ends share it, and
    /// on both when the session crossed noon or midnight.
    static func rangeLabel(from start: Date, to end: Date) -> String {
        let calendar = Calendar.current
        func minutes(_ date: Date) -> Int {
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
        let startMinutes = minutes(start)
        let endMinutes = minutes(end)
        let endLabel = TimeFormatting.clockLabel(minutesFromMidnight: endMinutes)
        let sameHalf = (startMinutes < 12 * 60) == (endMinutes < 12 * 60)
            && calendar.isDate(start, inSameDayAs: end)
        let startLabel = TimeFormatting.clockLabel(minutesFromMidnight: startMinutes)
        if sameHalf {
            return "\(startLabel.dropLast(2))-\(endLabel)"
        }
        return "\(startLabel)-\(endLabel)"
    }
}

/// The prompt's questions — extracted from the sheet so snapshots can render
/// it directly; ScrollView contents don't draw under ImageRenderer.
struct SessionReflectionForm: View {
    let tint: Color
    @Binding var mood: SessionMood?
    @Binding var feelings: Set<String>
    @Binding var health: Set<String>
    @Binding var notes: String

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Spacer(minLength: 0)
            moodQuestion
            feelingsQuestion
            healthQuestion
            notesQuestion
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.vertical, 24)
    }

    private var moodQuestion: some View {
        VStack(alignment: .leading, spacing: 12) {
            questionLabel("How are you feeling?")
            FlowLayout(spacing: 10) {
                ForEach(SessionMood.allCases) { option in
                    // One mood at a time, and tapping the chosen one clears
                    // it — there's no "no answer" chip to go back to.
                    chip(isOn: mood == option) {
                        mood = mood == option ? nil : option
                    } content: {
                        Text(option.label)
                            .font(.system(size: 16, weight: .semibold))
                    }
                }
            }
        }
    }

    private var feelingsQuestion: some View {
        VStack(alignment: .leading, spacing: 12) {
            questionLabel("What are you feeling?")
            MultiSelectSearchField(
                placeholder: "Add a feeling…",
                options: SessionReflection.feelingOptions,
                vocabularyKey: "feelings",
                tint: tint,
                selection: $feelings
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

    private var healthQuestion: some View {
        VStack(alignment: .leading, spacing: 12) {
            questionLabel("Health")
            MultiSelectSearchField(
                placeholder: "Add a symptom…",
                options: SessionReflection.healthOptions,
                vocabularyKey: "health",
                tint: tint,
                selection: $health
            )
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

import SwiftUI

/// The full-screen prompt that follows a finished session, and the same form
/// opened by hand for an entry with no session behind it: what it was and how
/// long it ran, and one box to say whatever there is to say about it. Skip
/// leaves the session logged with nothing attached.
struct SessionReflectionSheet: View {
    let state: AppState
    let pending: PendingReflection

    @State private var notes = ""
    /// When a fresh entry happened — now by default, editable so something
    /// from earlier in the day still files at the time it happened.
    @State private var entryTime: Date
    /// The Delete Entry press, waiting on its confirmation.
    @State private var isConfirmingDelete = false

    init(state: AppState, pending: PendingReflection) {
        self.state = state
        self.pending = pending
        _notes = State(initialValue: pending.initialReflection?.notes ?? "")
        _entryTime = State(initialValue: pending.startDate)
    }

    /// A standalone entry being written now is the only thing that gets to
    /// say when it happened; everything else has a time on the record.
    private var showsTime: Bool { pending.source == .newEntry }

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
                        SessionReflectionForm(showsTime: showsTime,
                                              time: $entryTime,
                                              notes: $notes)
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
                // A fresh entry files at whatever time its form says; every
                // other one keeps the moment it was opened for.
                onPrimary: {
                    state.saveReflection(SessionReflection(notes: notes),
                                         at: showsTime ? entryTime : nil)
                }
            )
        }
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
            Text("Entry")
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

/// The prompt's one question — extracted from the sheet so snapshots can
/// render it directly; ScrollView contents don't draw under ImageRenderer.
///
/// It used to ask a page of them: an overall mood, feeling chips, health
/// chips, and for a meal what went into it and how it sat. Everything is said
/// in the one box now.
struct SessionReflectionForm: View {
    /// Shown while an entry is being written now — one from earlier in the
    /// day files at whatever time this is set to. Hidden for a session, and
    /// when reopening an entry whose time is already on the record.
    var showsTime: Bool = false
    @Binding var time: Date
    @Binding var notes: String

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Spacer(minLength: 0)
            if showsTime {
                timeQuestion
            }
            notesQuestion
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.vertical, 24)
    }

    /// When it happened: now by default, earlier if it's being backfilled.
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

    private var notesQuestion: some View {
        VStack(alignment: .leading, spacing: 12) {
            questionLabel("Add some thoughts")
            ZStack(alignment: .topLeading) {
                TextEditor(text: $notes)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.textPrimary)
                    .scrollContentBackground(.hidden)
                    .frame(height: 220)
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
}

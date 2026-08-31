import SwiftUI

/// Shared geometry for the sleep entry grids: each window is one full-width
/// row of 15-minute cells.
enum SleepLayout {
    static let cellGap: CGFloat = 2
    static let cellHeight: CGFloat = 30

    static func cellWidth(available: CGFloat, slots: Int) -> CGFloat {
        max(3, (available - CGFloat(slots - 1) * cellGap) / CGFloat(slots))
    }
}

/// The full-screen sleep entry: pick the morning it describes, then set the
/// bed and wake times by clicking or dragging across the quarter-hour cells
/// (or the clock fields under them). Every change saves immediately, so the
/// X closes it.
struct SleepEntrySheet: View {
    @Bindable var state: AppState
    /// The wake morning the entry is keyed by — whichever day the sheet was
    /// opened for, editable from the date chip.
    @State private var date: Date

    init(state: AppState) {
        self._state = Bindable(state)
        self._date = State(initialValue: state.sleepEntryDate)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Sleep Entry")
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

            GeometryReader { geo in
                ScrollView {
                    // The measured width caps with the column, or the grids
                    // would size themselves for the whole window.
                    SleepEntryContent(
                        state: state, date: date,
                        availableWidth: min(geo.size.width, DaySummaryLayout.maxContentWidth) - 48
                    )
                        .padding(.horizontal, 24)
                        .padding(.vertical, 24)
                        // Fresh state per night, so a notes draft can never
                        // leak from one day into another.
                        .id(DayRows.key(for: date))
                        .sheetContentWidth()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }
}

/// The two windows and their clock fields — kept ScrollView-free so snapshots
/// can render them.
struct SleepEntryContent: View {
    let state: AppState
    /// The wake morning the entry is keyed by.
    let date: Date
    let availableWidth: CGFloat

    /// The thoughts field is drafted locally and committed after a pause (or
    /// on close) — writing the store on every keystroke would re-upload every
    /// sync payload per character.
    @State private var notesDraft = ""
    @State private var notesCommit: Task<Void, Never>?

    private var dateKey: String { DayRows.key(for: date) }

    var body: some View {
        let entry = state.sleepStore.entry(for: dateKey)
        VStack(alignment: .leading, spacing: 32) {
            window(
                label: "Last night's bed time",
                kind: .night,
                window: SleepEntry.nightWindow,
                selectedSlot: entry?.bedSlot,
                keyPath: \.bedMinutes,
                fallback: -150
            )
            window(
                label: "Today's wake time",
                kind: .morning,
                window: SleepEntry.morningWindow,
                selectedSlot: entry?.wakeSlot,
                keyPath: \.wakeMinutes,
                fallback: 420
            )
            symptomsQuestion
            notesQuestion
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { notesDraft = state.sleepStore.entry(for: dateKey)?.notes ?? "" }
        .onDisappear {
            notesCommit?.cancel()
            commitNotes()
        }
    }

    // MARK: - Symptoms and thoughts

    private var symptomsQuestion: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Any symptoms?")
                .font(.system(size: 17))
                .foregroundStyle(Theme.textSecondary)
            MultiSelectSearchField(
                placeholder: "Add a symptom…",
                options: SleepEntry.symptomOptions,
                vocabularyKey: "sleepSymptoms",
                tint: Theme.nightBright,
                selection: Binding(
                    get: { Set(state.sleepStore.entry(for: dateKey)?.symptoms ?? []) },
                    set: { picked in
                        var entry = currentEntry
                        entry.symptoms = SessionReflectionSheet.ordered(
                            picked, canonical: SleepEntry.symptomOptions)
                        state.sleepStore.setEntry(entry)
                    }
                )
            )
        }
    }

    private var notesQuestion: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add some thoughts")
                .font(.system(size: 17))
                .foregroundStyle(Theme.textSecondary)
            ZStack(alignment: .topLeading) {
                TextEditor(text: $notesDraft)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.textPrimary)
                    .scrollContentBackground(.hidden)
                    .frame(height: 110)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                if notesDraft.isEmpty {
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
            .onChange(of: notesDraft) { _, _ in
                notesCommit?.cancel()
                notesCommit = Task {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled else { return }
                    commitNotes()
                }
            }
        }
    }

    private var currentEntry: SleepEntry {
        state.sleepStore.entry(for: dateKey)
            ?? SleepEntry(dateKey: dateKey, bedMinutes: nil, wakeMinutes: nil)
    }

    private func commitNotes() {
        var entry = currentEntry
        guard entry.notes != notesDraft else { return }
        entry.notes = notesDraft
        state.sleepStore.setEntry(entry)
    }

    private func window(
        label: String,
        kind: SleepCellsRow.Kind,
        window: (Int, Int),
        selectedSlot: Int?,
        keyPath: WritableKeyPath<SleepEntry, Int?>,
        fallback: Int
    ) -> some View {
        let slots = SleepEntry.slots(in: window)
        let cellWidth = SleepLayout.cellWidth(available: availableWidth, slots: slots)
        return VStack(alignment: .leading, spacing: 12) {
            Text(label)
                .font(.system(size: 17))
                .foregroundStyle(Theme.textSecondary)
            hourNumbers(window: window, slots: slots, cellWidth: cellWidth)
            SelectableSleepCells(
                kind: kind, slots: slots, selectedSlot: selectedSlot, cellWidth: cellWidth,
                onSelect: { set(keyPath, slot: $0, window: window) },
                onDeselect: { clear(keyPath) }
            )
            timeField(keyPath: keyPath, window: window, fallback: fallback)
        }
    }

    /// Hour labels laid out as one invisible cell per grid slot — the exact
    /// structure of the row below — so each label sits over its hour's first
    /// cell and can never drift out of alignment.
    private func hourNumbers(window: (Int, Int), slots: Int, cellWidth: CGFloat) -> some View {
        HStack(spacing: SleepLayout.cellGap) {
            ForEach(0..<slots, id: \.self) { slot in
                Color.clear
                    .frame(width: cellWidth, height: 22)
                    .overlay {
                        if slot.isMultiple(of: SleepEntry.slotsPerHour) {
                            Text(hourLabel(minutes: window.0 + slot * SleepEntry.slotMinutes))
                                .font(.system(size: 15))
                                .foregroundStyle(Theme.textPrimary)
                                .fixedSize()
                        }
                    }
            }
        }
    }

    /// A bare clock hour ("8", "12", "3") for the minutes-from-midnight the
    /// slot starts at; the window's span makes am/pm obvious.
    private func hourLabel(minutes: Int) -> String {
        let normalized = ((minutes % 1440) + 1440) % 1440
        var hour = (normalized / 60) % 12
        if hour == 0 { hour = 12 }
        return "\(hour)"
    }

    private func set(_ keyPath: WritableKeyPath<SleepEntry, Int?>, slot: Int, window: (Int, Int)) {
        var entry = state.sleepStore.entry(for: dateKey)
            ?? SleepEntry(dateKey: dateKey, bedMinutes: nil, wakeMinutes: nil)
        entry[keyPath: keyPath] = SleepEntry.minutes(forSlot: slot, window: window)
        state.sleepStore.setEntry(entry)
    }

    private func clear(_ keyPath: WritableKeyPath<SleepEntry, Int?>) {
        guard var entry = state.sleepStore.entry(for: dateKey) else { return }
        entry[keyPath: keyPath] = nil
        state.sleepStore.setEntry(entry) // drops the entry entirely if both times are now nil
    }

    /// A clock field bound straight to the picked night's entry — editing it
    /// saves.
    private func timeField(
        keyPath: WritableKeyPath<SleepEntry, Int?>,
        window: (Int, Int),
        fallback: Int
    ) -> some View {
        let dayStart = Calendar.current.startOfDay(for: date)
        let stored = state.sleepStore.entry(for: dateKey)?[keyPath: keyPath]
        let selection = Binding<Date>(
            get: { dayStart.addingTimeInterval(Double(stored ?? fallback) * 60) },
            set: { newValue in
                let raw = Int(newValue.timeIntervalSince(dayStart) / 60)
                // In a window reaching back before midnight, a picker time
                // like 9:30 PM belongs to the previous evening.
                let adjusted = raw >= 12 * 60 && window.0 < 0 ? raw - 24 * 60 : raw
                let clamped = min(max(adjusted, window.0), window.1 - SleepEntry.slotMinutes)
                let remainder = ((clamped % SleepEntry.slotMinutes) + SleepEntry.slotMinutes) % SleepEntry.slotMinutes
                var entry = state.sleepStore.entry(for: dateKey)
                    ?? SleepEntry(dateKey: dateKey, bedMinutes: nil, wakeMinutes: nil)
                entry[keyPath: keyPath] = clamped - remainder
                state.sleepStore.setEntry(entry)
            }
        )
        return HStack(spacing: 8) {
            TypeIcon(symbol: "clock", size: 14)
                .foregroundStyle(stored == nil ? Theme.textSecondary : Theme.textPrimary)
            DatePicker("", selection: selection, displayedComponents: .hourAndMinute)
                .labelsHidden()
                #if os(macOS)
                .datePickerStyle(.field)
                #else
                .datePickerStyle(.compact)
                #endif
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(width: 160, alignment: .leading)
        .background(Theme.chip)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }
}

/// SleepCellsRow that sets the boundary slot on click or drag — slide across
/// the cells and the boundary follows. Tapping the already-selected boundary
/// cell clears it (`onDeselect`).
struct SelectableSleepCells: View {
    let kind: SleepCellsRow.Kind
    let slots: Int
    let selectedSlot: Int?
    let cellWidth: CGFloat
    let onSelect: (Int) -> Void
    var onDeselect: (() -> Void)? = nil
    var cellGap: CGFloat = SleepLayout.cellGap
    var cellHeight: CGFloat = SleepLayout.cellHeight

    // Gesture bookkeeping: whether this touch has become a drag, and what was
    // selected when it began (the selection mutates mid-gesture).
    @State private var firstSlot: Int?
    @State private var initialSelected: Int?
    @State private var movedOff = false

    var body: some View {
        SleepCellsRow(kind: kind, slots: slots, selectedSlot: selectedSlot,
                      cellWidth: cellWidth, cellGap: cellGap, cellHeight: cellHeight)
            .contentShape(Rectangle())
            // Click or drag across the cells to slide the boundary. The rows
            // are short, so claiming drags here still leaves the rest of the
            // sheet free to scroll.
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let slot = slot(at: value.location.x)
                        if firstSlot == nil {
                            firstSlot = slot
                            initialSelected = selectedSlot
                        } else if slot != firstSlot {
                            movedOff = true
                        }
                        onSelect(slot)
                    }
                    .onEnded { _ in
                        // A stationary click on the current boundary clears it.
                        if !movedOff, let onDeselect, firstSlot == initialSelected {
                            onDeselect()
                        }
                        firstSlot = nil
                        initialSelected = nil
                        movedOff = false
                    }
            )
    }

    private func slot(at x: CGFloat) -> Int {
        let step = cellWidth + cellGap
        return min(max(Int((x / step).rounded(.down)), 0), slots - 1)
    }
}

/// The 15-minute cells for one window of one night.
struct SleepCellsRow: View {
    enum Kind { case night, morning }
    let kind: Kind
    let slots: Int
    let selectedSlot: Int?
    let cellWidth: CGFloat
    var cellGap: CGFloat = SleepLayout.cellGap
    var cellHeight: CGFloat = SleepLayout.cellHeight

    var body: some View {
        HStack(spacing: cellGap) {
            ForEach(0..<slots, id: \.self) { slot in
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(color(for: slot))
                    .frame(width: cellWidth, height: cellHeight)
            }
        }
    }

    private func color(for slot: Int) -> Color {
        guard let selectedSlot else { return Theme.cellEmpty }
        switch kind {
        case .night:
            // Asleep from bedtime to the end of the window; bedtime cell bright.
            if slot == selectedSlot { return Theme.nightBright }
            if slot > selectedSlot { return Theme.nightDim }
            return Theme.cellEmpty
        case .morning:
            // Asleep from the start of the window until waking; wake cell bright.
            if slot == selectedSlot { return Theme.morningBright }
            if slot < selectedSlot { return Theme.morningDim }
            return Theme.cellEmpty
        }
    }
}

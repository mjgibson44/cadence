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
/// bed and wake times in the clock fields, or by clicking or dragging across
/// the quarter-hour cells under them. Nothing is kept until Save; Cancel, or
/// the X, leaves every night as it was.
struct SleepEntrySheet: View {
    @Bindable var state: AppState
    /// The wake morning the entry is keyed by — whichever day the sheet was
    /// opened for, editable from the date chip.
    @State private var date: Date
    /// Edits not yet saved, a draft per night — so moving the date chip to
    /// another morning and back loses nothing, and Save keeps them all.
    @State private var drafts: [String: SleepEntry] = [:]

    init(state: AppState) {
        self._state = Bindable(state)
        self._date = State(initialValue: state.sleepEntryDate)
    }

    private var dateKey: String { DayRows.key(for: date) }

    private func stored(_ key: String) -> SleepEntry {
        state.sleepStore.entry(for: key) ?? SleepEntry(dateKey: key, bedMinutes: nil, wakeMinutes: nil)
    }

    private var draft: Binding<SleepEntry> {
        Binding(get: { drafts[dateKey] ?? stored(dateKey) },
                set: { drafts[dateKey] = $0 })
    }

    private var hasChanges: Bool {
        drafts.contains { $0.value != stored($0.key) }
    }

    private func save() {
        for (key, entry) in drafts where entry != stored(key) {
            // An entry cleared of everything is a delete, as it always was.
            state.sleepStore.setEntry(entry)
        }
        state.activePanel = nil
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
                        state: state, date: date, draft: draft,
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
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SheetFooter(primaryLabel: "Save", primaryEnabled: hasChanges,
                        onCancel: { state.activePanel = nil },
                        onPrimary: save)
        }
    }
}

/// The two windows and their clock fields — kept ScrollView-free so snapshots
/// can render them.
struct SleepEntryContent: View {
    let state: AppState
    /// The wake morning the entry is keyed by.
    let date: Date
    /// The night being edited — the sheet's draft, kept only on Save.
    @Binding var draft: SleepEntry
    let availableWidth: CGFloat

    var body: some View {
        let entry: SleepEntry? = draft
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
            totalRow(entry?.nightDurationMinutes)
            notesQuestion
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// How long the night was, once both ends are in — and updating as
    /// either is dragged.
    private func totalRow(_ minutes: Int?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("Total sleep")
                .font(.system(size: 17))
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 8)
            Text(minutes.map(TimeFormatting.durationLabel) ?? "—")
                .font(.system(size: 22, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(minutes == nil ? Theme.textTertiary : Theme.textPrimary)
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.15), value: minutes)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Thoughts

    private var notesQuestion: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add some thoughts")
                .font(.system(size: 17))
                .foregroundStyle(Theme.textSecondary)
            ZStack(alignment: .topLeading) {
                TextEditor(text: $draft.notes)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.textPrimary)
                    .scrollContentBackground(.hidden)
                    .frame(height: 110)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                if draft.notes.isEmpty {
                    Text("Enter thoughts here")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 14)
                        // The real field is underneath and must stay hittable.
                        .allowsHitTesting(false)
                }
            }
            .background(Theme.control)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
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
            // The question and its exact time on one line, then the cells to
            // drag it across.
            HStack(spacing: 12) {
                Text(label)
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                timeField(keyPath: keyPath, window: window, fallback: fallback)
            }
            hourNumbers(window: window, slots: slots, cellWidth: cellWidth)
            SelectableSleepCells(
                kind: kind, slots: slots, selectedSlot: selectedSlot, cellWidth: cellWidth,
                onSelect: { set(keyPath, slot: $0, window: window) },
                onDeselect: { clear(keyPath) }
            )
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
        draft[keyPath: keyPath] = SleepEntry.minutes(forSlot: slot, window: window)
    }

    private func clear(_ keyPath: WritableKeyPath<SleepEntry, Int?>) {
        draft[keyPath: keyPath] = nil
    }

    /// A clock field bound to the night's draft.
    private func timeField(
        keyPath: WritableKeyPath<SleepEntry, Int?>,
        window: (Int, Int),
        fallback: Int
    ) -> some View {
        let dayStart = Calendar.current.startOfDay(for: date)
        let stored = draft[keyPath: keyPath]
        let selection = Binding<Date>(
            get: { dayStart.addingTimeInterval(Double(stored ?? fallback) * 60) },
            set: { newValue in
                let raw = Int(newValue.timeIntervalSince(dayStart) / 60)
                draft[keyPath: keyPath] = SleepEntry.minutes(clock: raw, in: window)
            }
        )
        // The picker on its own; dimmed while it only offers a time rather
        // than holding one.
        return DatePicker("", selection: selection, displayedComponents: .hourAndMinute)
            .labelsHidden()
            #if os(macOS)
            .datePickerStyle(.field)
            .fixedSize()
            #else
            .datePickerStyle(.compact)
            #endif
            .opacity(stored == nil ? 0.6 : 1)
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

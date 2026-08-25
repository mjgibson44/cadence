import SwiftUI

/// Shared geometry for the sleep grids (main list and entry sheet).
enum SleepLayout {
    static let cellGap: CGFloat = 5
    /// Narrow-window fallback so all 32 cells still fit without overflowing.
    static let tightCellGap: CGFloat = 2
    static let groupGap: CGFloat = 24
    static let labelWidth: CGFloat = 64
    static let labelGap: CGFloat = 12
    static let cellHeight: CGFloat = 30
    static let slots = SleepEntry.slotsPerWindow

    /// The cell width + gap that fit `available`: the Day grid's 5pt gap when
    /// there's room, else the tight gap with a smaller cell floor. The grid
    /// must never overflow its page — overflow makes the surrounding VStack
    /// wider than the window and shifts the other chrome.
    static func metrics(available: CGFloat) -> (cellWidth: CGFloat, cellGap: CGFloat) {
        let comfortable = cellWidth(available: available, gap: cellGap, minimum: 0)
        if comfortable >= 8 { return (comfortable, cellGap) }
        return (cellWidth(available: available, gap: tightCellGap, minimum: 3), tightCellGap)
    }

    static func cellWidth(available: CGFloat, gap: CGFloat = cellGap, minimum: CGFloat = 6) -> CGFloat {
        let fixed = labelWidth + labelGap + groupGap + 2 * CGFloat(slots - 1) * gap
        // Floored so rounding can never push the row past the page width.
        return max(minimum, ((available - fixed) / CGFloat(slots * 2)).rounded(.down))
    }

    static func groupWidth(cellWidth: CGFloat, gap: CGFloat = cellGap) -> CGFloat {
        CGFloat(slots) * cellWidth + CGFloat(slots - 1) * gap
    }
}

/// Which sleep column (window + 30-min slot) the pointer is hovering over.
struct SleepHover: Equatable {
    let kind: SleepCellsRow.Kind
    let slot: Int
}

/// One row per night: bedtime in the 8pm–1am window, wake in 6–11am,
/// 30-minute cells, with the boundary cell drawn bright.
struct SleepView: View {
    @Bindable var state: AppState
    @State private var hovered: SleepHover?

    var body: some View {
        let rows = DayRows.rows(from: state.sleepStore.earliestDate)
        // Today is pinned at the bottom, so the scroll list stops before it.
        let todayRow = rows.last(where: \.isToday)
        let scrollRows = todayRow == nil ? rows : rows.dropLast().map { $0 }

        GeometryReader { geo in
            let metrics = SleepLayout.metrics(available: geo.size.width - 40)
            // Row height matches the Day grid's rendered cell so all pages
            // show consistent row heights for a given window size.
            let rowHeight = DayGridLayout.matchingCell(pageWidth: geo.size.width)

            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    SleepWindowsHeader(cellWidth: metrics.cellWidth, cellGap: metrics.cellGap, hovered: hovered)
                        .padding(.horizontal, 20)
                        .padding(.top, 12)
                        .padding(.bottom, 12)

                    ScrollViewReader { proxy in
                        ScrollView {
                            SleepDayList(store: state.sleepStore, rows: scrollRows, cellWidth: metrics.cellWidth,
                                         cellGap: metrics.cellGap, cellHeight: rowHeight, hovered: hovered)
                                .padding(.bottom, 16)
                        }
                        .onAppear {
                            if let last = scrollRows.last {
                                proxy.scrollTo(last.key, anchor: .bottom)
                            }
                        }
                    }

                    if let todayRow {
                        Rectangle().fill(Theme.divider).frame(height: 1)
                        SleepDayList(store: state.sleepStore, rows: [todayRow], cellWidth: metrics.cellWidth,
                                     cellGap: metrics.cellGap, cellHeight: rowHeight, hovered: hovered,
                                     pinnedToday: true)
                            .padding(.top, 16)
                            .padding(.bottom, 12)
                    }
                }
                .frame(width: geo.size.width, alignment: .leading)
                .onContinuousHover(coordinateSpace: .local) { phase in
                    switch phase {
                    case .active(let location):
                        hovered = sleepHover(atX: location.x, cellWidth: metrics.cellWidth, cellGap: metrics.cellGap)
                    case .ended:
                        hovered = nil
                    }
                }

                bottomBar(metrics: metrics)
            }
            // Pin to the window width so any residual overflow clips instead
            // of widening the stack and re-centering the divider/bottom bar.
            .frame(width: geo.size.width, alignment: .leading)
        }
    }

    /// Which column the pointer sits over, from its x within the grid.
    private func sleepHover(atX x: CGFloat, cellWidth: CGFloat, cellGap: CGFloat) -> SleepHover? {
        // Side padding plus the label column now on the left.
        let start: CGFloat = 20 + SleepLayout.labelWidth + SleepLayout.labelGap
        let step = cellWidth + cellGap
        let groupWidth = SleepLayout.groupWidth(cellWidth: cellWidth, gap: cellGap)
        let nightX = x - start
        if nightX >= 0, nightX < groupWidth {
            let slot = Int(nightX / step)
            if slot >= 0, slot < SleepLayout.slots { return SleepHover(kind: .night, slot: slot) }
        }
        let morningX = x - (start + groupWidth + SleepLayout.groupGap)
        if morningX >= 0, morningX < groupWidth {
            let slot = Int(morningX / step)
            if slot >= 0, slot < SleepLayout.slots { return SleepHover(kind: .morning, slot: slot) }
        }
        return nil
    }

    /// Today's bed and wake times as editable inputs, each sitting under the
    /// window it belongs to.
    private func bottomBar(metrics: (cellWidth: CGFloat, cellGap: CGFloat)) -> some View {
        let groupWidth = SleepLayout.groupWidth(cellWidth: metrics.cellWidth, gap: metrics.cellGap)
        return HStack(spacing: SleepLayout.labelGap) {
            Color.clear.frame(width: SleepLayout.labelWidth, height: 1)
            HStack(spacing: SleepLayout.groupGap) {
                timeField(keyPath: \.bedMinutes, window: SleepEntry.nightWindow,
                          fallback: -150, width: groupWidth)
                timeField(keyPath: \.wakeMinutes, window: SleepEntry.morningWindow,
                          fallback: 420, width: groupWidth)
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }

    /// A clock field bound straight to today's entry — editing it saves.
    private func timeField(
        keyPath: WritableKeyPath<SleepEntry, Int?>,
        window: (Int, Int),
        fallback: Int,
        width: CGFloat
    ) -> some View {
        let key = DayRows.key(for: Date())
        let dayStart = Calendar.current.startOfDay(for: Date())
        let stored = state.sleepStore.entry(for: key)?[keyPath: keyPath]
        let selection = Binding<Date>(
            get: { dayStart.addingTimeInterval(Double(stored ?? fallback) * 60) },
            set: { newValue in
                let raw = Int(newValue.timeIntervalSince(dayStart) / 60)
                // A picker time like 9:30 PM belongs to the previous evening.
                let adjusted = raw >= 12 * 60 && window.1 <= 12 * 60 ? raw - 24 * 60 : raw
                let clamped = min(max(adjusted, window.0), window.1 - SleepEntry.slotMinutes)
                let remainder = ((clamped % SleepEntry.slotMinutes) + SleepEntry.slotMinutes) % SleepEntry.slotMinutes
                var entry = state.sleepStore.entry(for: key)
                    ?? SleepEntry(dateKey: key, bedMinutes: nil, wakeMinutes: nil)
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
        .frame(width: width, alignment: .leading)
        .background(Theme.chip)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }

}

/// The nightly rows — kept ScrollView-free so snapshots can render it.
/// Click (or drag across) a cell to set that night's bed/wake time in place.
struct SleepDayList: View {
    let store: SleepStore
    let rows: [DayRow]
    let cellWidth: CGFloat
    var cellGap: CGFloat = SleepLayout.cellGap
    var cellHeight: CGFloat = SleepLayout.cellHeight
    var hovered: SleepHover?
    /// Rendering the pinned bottom row: no month divider or edge tabs, and
    /// the label reads "Today".
    var pinnedToday: Bool = false

    var body: some View {
        VStack(spacing: DayGridLayout.rowGap) {
            ForEach(rows) { row in
                if row.isFirstOfMonth && !pinnedToday {
                    MonthDivider(label: row.monthLabel, labelColumnWidth: SleepLayout.labelWidth)
                        .padding(.horizontal, 20)
                }
                sleepRow(row, cellWidth: cellWidth)
                    .id(row.key)
            }
        }
    }

    private func sleepRow(_ row: DayRow, cellWidth: CGFloat) -> some View {
        let entry = store.entry(for: row.key)
        return HStack(spacing: SleepLayout.labelGap) {
            DayRowLabel(dayNumber: row.dayNumber, weekdayLetter: row.weekdayLetter, isToday: pinnedToday)
                .frame(width: SleepLayout.labelWidth, alignment: .leading)
            HStack(spacing: SleepLayout.groupGap) {
                SelectableSleepCells(kind: .night, selectedSlot: entry?.bedSlot, cellWidth: cellWidth, onSelect: { slot in
                    set(\.bedMinutes, row: row, slot: slot, window: SleepEntry.nightWindow)
                }, onDeselect: {
                    clear(\.bedMinutes, row: row)
                }, cellGap: cellGap, cellHeight: cellHeight, hoveredSlot: hovered?.kind == .night ? hovered?.slot : nil)
                SelectableSleepCells(kind: .morning, selectedSlot: entry?.wakeSlot, cellWidth: cellWidth, onSelect: { slot in
                    set(\.wakeMinutes, row: row, slot: slot, window: SleepEntry.morningWindow)
                }, onDeselect: {
                    clear(\.wakeMinutes, row: row)
                }, cellGap: cellGap, cellHeight: cellHeight, hoveredSlot: hovered?.kind == .morning ? hovered?.slot : nil)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .overlay {
            if row.isToday && !pinnedToday {
                HStack {
                    EdgeTab(side: .leading)
                    Spacer()
                    EdgeTab(side: .trailing)
                }
            }
        }
    }

    private func set(_ keyPath: WritableKeyPath<SleepEntry, Int?>, row: DayRow, slot: Int, window: (Int, Int)) {
        var entry = store.entry(for: row.key)
            ?? SleepEntry(dateKey: row.key, bedMinutes: nil, wakeMinutes: nil)
        entry[keyPath: keyPath] = SleepEntry.minutes(forSlot: slot, window: window)
        store.setEntry(entry)
    }

    private func clear(_ keyPath: WritableKeyPath<SleepEntry, Int?>, row: DayRow) {
        guard var entry = store.entry(for: row.key) else { return }
        entry[keyPath: keyPath] = nil
        store.setEntry(entry) // drops the entry entirely if both times are now nil
    }
}

/// SleepCellsRow that sets the boundary slot on click or drag — shared by the
/// main Sleep list and the entry sheet. Tapping the already-selected boundary
/// cell clears it (`onDeselect`).
struct SelectableSleepCells: View {
    let kind: SleepCellsRow.Kind
    let selectedSlot: Int?
    let cellWidth: CGFloat
    let onSelect: (Int) -> Void
    var onDeselect: (() -> Void)? = nil
    var cellGap: CGFloat = SleepLayout.cellGap
    var cellHeight: CGFloat = SleepLayout.cellHeight
    var hoveredSlot: Int? = nil

    // Gesture bookkeeping: whether this touch has become a sideways drag, and
    // what was selected when it began (the selection mutates mid-gesture).
    @State private var isPanning = false
    @State private var firstSlot: Int?
    @State private var initialSelected: Int?
    @State private var movedOff = false

    /// How far sideways a touch must travel before it counts as setting times
    /// rather than scrolling the list.
    private let panThreshold: CGFloat = 6

    var body: some View {
        SleepCellsRow(kind: kind, selectedSlot: selectedSlot, cellWidth: cellWidth,
                      cellGap: cellGap, cellHeight: cellHeight, hoveredSlot: hoveredSlot)
            .contentShape(Rectangle())
            // simultaneousGesture, not gesture: an exclusive recognizer with
            // minimumDistance 0 swallowed every touch, so the page couldn't be
            // scrolled by dragging over the grid — the only place you'd
            // naturally put your thumb. Sharing the touch lets the ScrollView
            // handle vertical movement while this handles sideways movement.
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let dx = abs(value.translation.width)
                        let dy = abs(value.translation.height)
                        // Stay out of the way until the drag is clearly sideways,
                        // so a vertical swipe scrolls instead of editing times.
                        guard isPanning || (dx > panThreshold && dx > dy) else { return }
                        if !isPanning {
                            isPanning = true
                            initialSelected = selectedSlot
                            firstSlot = slot(at: value.startLocation.x)
                        }
                        let slot = slot(at: value.location.x)
                        if slot != firstSlot { movedOff = true }
                        onSelect(slot)
                    }
                    .onEnded { value in
                        let dx = abs(value.translation.width)
                        let dy = abs(value.translation.height)
                        if !isPanning, dx <= panThreshold, dy <= panThreshold {
                            // A tap: set the time, or clear it when tapping the
                            // cell that's already the boundary.
                            let slot = slot(at: value.location.x)
                            if slot == selectedSlot, let onDeselect {
                                onDeselect()
                            } else {
                                onSelect(slot)
                            }
                        } else if isPanning, !movedOff, let onDeselect,
                                  firstSlot == initialSelected {
                            onDeselect()
                        }
                        isPanning = false
                        firstSlot = nil
                        initialSelected = nil
                        movedOff = false
                    }
            )
    }

    private func slot(at x: CGFloat) -> Int {
        let step = cellWidth + cellGap
        return min(max(Int((x / step).rounded(.down)), 0), SleepLayout.slots - 1)
    }
}

/// The window titles plus the hour numbers beneath them.
struct SleepWindowsHeader: View {
    let cellWidth: CGFloat
    var cellGap: CGFloat = SleepLayout.cellGap
    var hovered: SleepHover?

    var body: some View {
        let groupWidth = SleepLayout.groupWidth(cellWidth: cellWidth, gap: cellGap)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: SleepLayout.groupGap) {
                windowLabel("Sleep", width: groupWidth)
                windowLabel("Wake", width: groupWidth)
                Spacer(minLength: 0)
            }
            HStack(spacing: SleepLayout.groupGap) {
                hourNumbers([9, 10, 11, 12],
                            highlighted: hovered?.kind == .night ? hovered.map(\.slot) : nil)
                hourNumbers([6, 7, 8, 9],
                            highlighted: hovered?.kind == .morning ? hovered.map(\.slot) : nil)
                Spacer(minLength: 0)
            }
        }
        // Lines the header up over the cells, past the left label column.
        .padding(.leading, SleepLayout.labelWidth + SleepLayout.labelGap)
    }

    /// Plain column title, styled like the Summary page's column labels.
    private func windowLabel(_ text: String, width: CGFloat) -> some View {
        Text(text)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
            .frame(width: width, alignment: .leading)
    }

    /// Hour labels laid out as one invisible cell per grid slot — the exact
    /// structure of the rows below — so each label is pinned to the leading
    /// edge of its hour's first cell and can never drift out of alignment.
    /// `highlighted` is the hovered slot index within this window.
    private func hourNumbers(_ hours: [Int], highlighted: Int?) -> some View {
        HStack(spacing: cellGap) {
            ForEach(0..<SleepLayout.slots, id: \.self) { slot in
                Color.clear
                    .frame(width: cellWidth, height: 24)
                    .overlay(alignment: .leading) {
                        if slot.isMultiple(of: SleepEntry.slotsPerHour) {
                            let hourIndex = slot / SleepEntry.slotsPerHour
                            Text("\(hours[hourIndex])")
                                .font(.system(size: 17))
                                .foregroundStyle(Theme.textPrimary)
                                .fixedSize()
                                .background {
                                    if highlighted.map({ $0 / SleepEntry.slotsPerHour }) == hourIndex {
                                        RoundedRectangle(cornerRadius: Theme.radius)
                                            .fill(Theme.cellHover)
                                            .frame(width: 22, height: 24)
                                    }
                                }
                        }
                    }
            }
        }
    }
}

/// Ten 30-minute cells for one window of one night.
struct SleepCellsRow: View {
    enum Kind { case night, morning }
    let kind: Kind
    let selectedSlot: Int?
    let cellWidth: CGFloat
    var cellGap: CGFloat = SleepLayout.cellGap
    var cellHeight: CGFloat = SleepLayout.cellHeight
    var hoveredSlot: Int? = nil

    var body: some View {
        HStack(spacing: cellGap) {
            ForEach(0..<SleepLayout.slots, id: \.self) { slot in
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(color(for: slot))
                    .frame(width: cellWidth, height: cellHeight)
                    // Brightening (rather than a color swap) marks the hovered
                    // column on filled and empty cells alike.
                    .brightness(slot == hoveredSlot ? 0.15 : 0)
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

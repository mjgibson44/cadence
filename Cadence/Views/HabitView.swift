import SwiftUI

/// Shared geometry for the habit grid.
enum HabitLayout {
    // Column/row gaps match the Day grid so the two read as one system.
    static let colGap: CGFloat = 5
    static let rowGap: CGFloat = 5
    static let labelWidth: CGFloat = 64
    static let labelGap: CGFloat = 12
    static let dividerHeight: CGFloat = 28

    /// Columns never shrink below this — past it the cells stop being
    /// tappable and the streak numbers stop being readable. With many habits
    /// the grid pans horizontally instead of squeezing.
    static let minCellWidth: CGFloat = 22

    /// Cell size: never larger than the Day grid's rendered cell (`maxCell`),
    /// never smaller than `minCellWidth`.
    static func cellWidth(available: CGFloat, habitCount: Int, maxCell: CGFloat) -> CGFloat {
        let count = max(habitCount, 1)
        let fitWidth = (available - labelWidth - labelGap - CGFloat(count - 1) * colGap) / CGFloat(count)
        return min(maxCell, max(minCellWidth, fitWidth))
    }

    /// Width the habit columns need at this cell size.
    static func columnsWidth(cellWidth: CGFloat, habitCount: Int) -> CGFloat {
        let count = max(habitCount, 1)
        return CGFloat(count) * cellWidth + CGFloat(count - 1) * colGap
    }
}

/// Row scaffold shared by the name header, streak row, and day rows:
/// habit columns on the left, the label column on the right.
struct HabitGridRow<Label: View, Cell: View>: View {
    let habits: [Habit]
    let cellWidth: CGFloat
    /// Shared horizontal pan. The label column is outside it, so dates stay
    /// visible while the habit columns slide.
    var columnOffset: CGFloat = 0
    @ViewBuilder let cell: (Habit) -> Cell
    @ViewBuilder let label: () -> Label

    var body: some View {
        HStack(spacing: HabitLayout.labelGap) {
            label()
                .frame(width: HabitLayout.labelWidth, alignment: .leading)
            HStack(spacing: HabitLayout.colGap) {
                ForEach(habits) { habit in
                    cell(habit)
                        .frame(width: cellWidth)
                }
            }
            .offset(x: columnOffset)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Horizontal clip only: streak connectors are drawn outside the
            // row's vertical bounds, and `.clipped()` cut them off, leaving
            // square-cornered cells with gaps where a bar should be.
            .mask(Rectangle().padding(.vertical, -600))
        }
        .padding(.horizontal, 20)
    }
}

/// One column per habit, one row per day. Filled cells merge vertically so a
/// streak reads as a continuous bar, and the pinned top row shows each
/// habit's current streak count.
struct HabitView: View {
    @Bindable var state: AppState
    @State private var hoveredHabitId: String?
    /// Non-nil while the entry list is expanded, holding the date it edits.
    @State private var entryDate: Date?
    /// How far the habit columns are panned when they don't all fit.
    @State private var columnOffset: CGFloat = 0
    @State private var panStart: CGFloat = 0

    var body: some View {
        let habits = state.habitStore.enabledHabits
        let rows = DayRows.rows(from: state.habitStore.earliestCompletionDate)
        // Today is pinned at the bottom, so the scroll list stops before it.
        let todayRow = rows.last(where: \.isToday)
        let scrollRows = todayRow == nil ? rows : rows.dropLast().map { $0 }

        GeometryReader { geo in
            // Cells match the Day grid's rendered cell so all pages show
            // consistent row heights for a given window size.
            let dayCell = DayGridLayout.matchingCell(pageWidth: geo.size.width)
            let cellWidth = HabitLayout.cellWidth(available: geo.size.width - 40, habitCount: habits.count, maxCell: dayCell)
            // How much the columns overflow the space left of the labels.
            let visibleColumns = geo.size.width - 40 - HabitLayout.labelWidth - HabitLayout.labelGap
            let overflow = max(0, HabitLayout.columnsWidth(cellWidth: cellWidth, habitCount: habits.count) - visibleColumns)

            VStack(alignment: .leading, spacing: 0) {
                if habits.isEmpty {
                    emptyState
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        HabitHeaderRow(columnOffset: columnOffset, habits: habits, cellWidth: cellWidth, hoveredHabitId: hoveredHabitId)
                            .padding(.top, 24)
                            .padding(.bottom, 14)
                        Rectangle().fill(Theme.divider).frame(height: 1)

                        HabitStreakRow(columnOffset: columnOffset, store: state.habitStore, habits: habits, cellWidth: cellWidth, hoveredHabitId: hoveredHabitId)
                            .padding(.top, 16)
                            .padding(.bottom, 24)

                        ScrollViewReader { proxy in
                            ScrollView {
                                HabitDayList(columnOffset: columnOffset, store: state.habitStore, rows: scrollRows, habits: habits, cellWidth: cellWidth, hoveredHabitId: hoveredHabitId)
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
                            if entryDate == nil {
                                HabitDayList(columnOffset: columnOffset, store: state.habitStore, rows: [todayRow], habits: habits,
                                             cellWidth: cellWidth, hoveredHabitId: hoveredHabitId, pinnedToday: true)
                                    .padding(.top, 16)
                                    .padding(.bottom, 14)
                            } else {
                                // The entry list ticks today's habits off by
                                // name; the pinned row would say the same
                                // thing again in cells directly above it. Only
                                // the close button stays, in the container's
                                // top-right corner.
                                HStack(spacing: 0) {
                                    Spacer(minLength: 0)
                                    IconButton(symbol: "xmark", size: 14, box: 24) {
                                        entryDate = nil
                                    }
                                }
                                // Insets account for the hover box's slack
                                // around the 14pt glyph.
                                .padding(.top, 9)
                                .padding(.trailing, 15)
                                .padding(.bottom, 4)
                            }
                        }
                    }
                    .frame(width: geo.size.width, alignment: .leading)
                    .contentShape(Rectangle())
                    // Simultaneous, and only acts on clearly sideways drags:
                    // an exclusive gesture here would block the vertical scroll
                    // the same way it did on the Sleep page.
                    .simultaneousGesture(
                        overflow > 0
                        ? DragGesture(minimumDistance: 8)
                            .onChanged { value in
                                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                                columnOffset = min(0, max(-overflow, panStart + value.translation.width))
                            }
                            .onEnded { _ in panStart = columnOffset }
                        : nil
                    )
                    .onChange(of: overflow) {
                        // Fewer habits, or a wider window: don't leave the
                        // grid scrolled past its new end.
                        columnOffset = min(0, max(-overflow, columnOffset))
                        panStart = columnOffset
                    }
                    .onContinuousHover(coordinateSpace: .local) { phase in
                        switch phase {
                        case .active(let location):
                            hoveredHabitId = habitId(atX: location.x, cellWidth: cellWidth, habits: habits)
                        case .ended:
                            hoveredHabitId = nil
                        }
                    }
                }

                bottomBar(habits: habits)
            }
            // Pin to the window width so any residual overflow clips instead
            // of widening the stack and re-centering the divider/bottom bar.
            .frame(width: geo.size.width, alignment: .leading)
        }
    }

    /// Which habit column the pointer sits over, from its x within the grid.
    private func habitId(atX x: CGFloat, cellWidth: CGFloat, habits: [Habit]) -> String? {
        // Side padding plus the label column now on the left.
        let start: CGFloat = 20 + HabitLayout.labelWidth + HabitLayout.labelGap
        let step = cellWidth + HabitLayout.colGap
        guard x >= start else { return nil }
        let index = Int((x - start - columnOffset) / step)
        guard index >= 0, index < habits.count else { return nil }
        return habits[index].id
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func bottomBar(habits: [Habit]) -> some View {
        if let entryDate {
            HabitEntryList(
                state: state,
                date: entryDate,
                onPickDate: { self.entryDate = $0 }
            )
            // A long list may take the whole page; the grid above compresses.
            .layoutPriority(1)
        } else {
            statusRow(habits: habits)
        }
    }

    private func statusRow(habits: [Habit]) -> some View {
        let done = state.habitStore.completedCount(on: DayRows.key(for: Date()))
        return HStack(spacing: 8) {
            Text("\(done) of \(habits.count)")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .scalableTitle()
            Text("habits entered")
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
                .scalableTitle()
            Spacer(minLength: 8)
            ChipButton(label: "Enter Habits") { entryDate = Date() }
                .disabled(habits.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }
}

/// The habit checklist that expands in place at the bottom of the Habit page:
/// pick a date, tick habits off. Every tick saves immediately, so there are no
/// Cancel/Save buttons.
struct HabitEntryList: View {
    let state: AppState
    let date: Date
    let onPickDate: (Date) -> Void

    @State private var showDatePicker = false

    private var dateKey: String { DayRows.key(for: date) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text("Habit Entry")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .scalableTitle()
                dateChip
                Spacer(minLength: 8)
            }

            // Scrolls rather than growing without bound: with a long habit
            // list this container would otherwise push the grid off-screen.
            ScrollView {
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 28), GridItem(.flexible())],
                    alignment: .leading,
                    spacing: 10
                ) {
                    ForEach(state.habitStore.enabledHabits) { habit in
                        habitRow(habit)
                    }
                }
                .padding(.bottom, 4)
            }
            // Takes what it needs, up to the room it's given.
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }

    private var dateChip: some View {
        Button {
            showDatePicker.toggle()
        } label: {
            HStack(spacing: 7) {
                TypeIcon(symbol: "calendar", size: 13)
                    .foregroundStyle(Theme.textPrimary)
                Text(date.formatted(.dateTime.month(.abbreviated).day().year()))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.chip)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showDatePicker) {
            DatePicker("", selection: Binding(get: { date }, set: onPickDate),
                       in: ...Date(), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .padding(12)
        }
    }

    private func habitRow(_ habit: Habit) -> some View {
        let completed = state.habitStore.isCompleted(habit.id, on: dateKey)
        return HStack(spacing: 10) {
            TypeIcon(symbol: habit.icon, size: 14)
                .foregroundStyle(habit.color)
            Text(habit.name)
                .font(.system(size: 15))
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

/// Rotated habit names with their icons.
struct HabitHeaderRow: View {
    /// Shared horizontal pan; see HabitGridRow.
    var columnOffset: CGFloat = 0
    let habits: [Habit]
    let cellWidth: CGFloat
    var hoveredHabitId: String?

    private let nameHeight: CGFloat = 100

    var body: some View {
        HabitGridRow(habits: habits, cellWidth: cellWidth, columnOffset: columnOffset) { habit in
            VStack(spacing: 10) {
                Text(habit.name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: nameHeight, alignment: .leading)
                    .rotationEffect(.degrees(-90))
                    .frame(width: cellWidth, height: nameHeight)
                TypeIcon(symbol: habit.icon, size: 15)
                    .foregroundStyle(habit.color)
            }
            .padding(.vertical, 4)
            .background(habit.id == hoveredHabitId ? Theme.cellHover : .clear)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        } label: {
            // EmptyView would collapse the label column; this holds its width.
            Color.clear.frame(height: 1)
        }
    }
}

/// Current streak count per habit.
struct HabitStreakRow: View {
    /// Shared horizontal pan; see HabitGridRow.
    var columnOffset: CGFloat = 0
    let store: HabitStore
    let habits: [Habit]
    let cellWidth: CGFloat
    var hoveredHabitId: String?

    var body: some View {
        HabitGridRow(habits: habits, cellWidth: cellWidth, columnOffset: columnOffset) { habit in
            let streak = store.streak(for: habit.id)
            RoundedRectangle(cornerRadius: Theme.radius)
                .fill(streak > 0 ? habit.color : Theme.cellEmpty)
                .brightness(habit.id == hoveredHabitId ? 0.15 : 0)
                .frame(width: cellWidth, height: 44)
                .overlay {
                    Text("\(streak)")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(streak > 0 ? Theme.onFill : Theme.textSecondary)
                        .minimumScaleFactor(0.5)
                        .padding(.horizontal, 2)
                }
        } label: {
            Text("Streak")
                .font(.system(size: 17))
                .foregroundStyle(Theme.textSecondary)
        }
    }
}

/// The day rows — kept ScrollView-free so snapshots can render it.
struct HabitDayList: View {
    /// Shared horizontal pan; see HabitGridRow.
    var columnOffset: CGFloat = 0
    let store: HabitStore
    let rows: [DayRow]
    let habits: [Habit]
    let cellWidth: CGFloat
    var hoveredHabitId: String?
    /// Rendering the pinned bottom row: no month divider or edge tabs, and
    /// the label reads "Today".
    var pinnedToday: Bool = false

    var body: some View {
        VStack(spacing: HabitLayout.rowGap) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if row.isFirstOfMonth && !pinnedToday {
                    MonthDivider(label: row.monthLabel, labelColumnWidth: HabitLayout.labelWidth)
                        .padding(.horizontal, 20)
                }
                dayRow(
                    row,
                    previous: index > 0 ? rows[index - 1] : nil,
                    next: index < rows.count - 1 ? rows[index + 1] : nil
                )
                .id(row.key)
            }
        }
    }

    private func dayRow(_ row: DayRow, previous: DayRow?, next: DayRow?) -> some View {
        // Bars must flow through month dividers, so the connector above a
        // cell spans the divider's extra height when one sits in between.
        let gapAbove = row.isFirstOfMonth
            ? HabitLayout.rowGap * 2 + HabitLayout.dividerHeight
            : HabitLayout.rowGap
        return HabitGridRow(habits: habits, cellWidth: cellWidth, columnOffset: columnOffset) { habit in
            let completed = store.isCompleted(habit.id, on: row.key)
            let connectedAbove = completed && previous.map {
                store.isCompleted(habit.id, on: $0.key)
            } == true
            let connectedBelow = completed && next.map {
                store.isCompleted(habit.id, on: $0.key)
            } == true
            habitCell(color: habit.color, completed: completed, connectedAbove: connectedAbove,
                      connectedBelow: connectedBelow, gapAbove: gapAbove,
                      hovered: habit.id == hoveredHabitId)
                .contentShape(Rectangle())
                // Click any cell to check/uncheck that habit for that day.
                .onTapGesture {
                    store.setCompleted(!completed, habitId: habit.id, on: row.key)
                }
        } label: {
            DayRowLabel(dayNumber: row.dayNumber, weekdayLetter: row.weekdayLetter, isToday: pinnedToday)
        }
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

    private func habitCell(color: Color, completed: Bool, connectedAbove: Bool, connectedBelow: Bool, gapAbove: CGFloat, hovered: Bool) -> some View {
        UnevenRoundedRectangle(cornerRadii: RectangleCornerRadii(
            topLeading: connectedAbove ? 0 : Theme.radius,
            bottomLeading: connectedBelow ? 0 : Theme.radius,
            bottomTrailing: connectedBelow ? 0 : Theme.radius,
            topTrailing: connectedAbove ? 0 : Theme.radius
        ))
        .fill(completed ? color : Theme.cellEmpty)
        .frame(width: cellWidth, height: cellWidth)
        .overlay(alignment: .top) {
            if connectedAbove {
                // Overlaps a point into the cells at *both* ends. Butting
                // shapes exactly leaves a 1px seam wherever an edge lands on a
                // fractional pixel; overlapping only the lower end (as this
                // first did) just moved the seam to the top.
                Rectangle()
                    .fill(color)
                    .frame(width: cellWidth, height: gapAbove + 2)
                    .offset(y: -gapAbove - 1)
            }
        }
        // Brightening (rather than a color swap) marks the hovered column on
        // filled and empty cells alike.
        .brightness(hovered ? 0.15 : 0)
    }
}

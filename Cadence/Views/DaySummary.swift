import SwiftUI

/// Shared geometry for the day cards on the Day and Summary pages: a fixed
/// time column, a flexible detail column, and a trailing 12-cell grid that
/// every row lines up under.
enum DaySummaryLayout {
    /// The first column: what the row is (icon + name, in its color).
    static let labelColumnWidth: CGFloat = 120
    /// The second column: when it happened (or the count/duration).
    static let timeColumnWidth: CGFloat = 84
    static let columnGap: CGFloat = 12
    static let cellGap: CGFloat = 4
    static let cellHeight: CGFloat = 21
    static let cellCount = 12
    /// Between an expanded day's rows.
    static let rowGap: CGFloat = 18
    /// Between the lines inside one entry (its row, its answers, its note).
    static let entryLineGap: CGFloat = 5
    /// The day header's fixed height — fixed so the sticky-header math never
    /// has to measure it. Roomy, so each day block gets air above its rows.
    static let headerHeight: CGFloat = 58

    /// Cell width: the grid fills everything past the two fixed columns, so
    /// the cells widen with the window instead of leaving a gap. Floored so a
    /// phone still draws all twelve.
    static func cellWidth(pageWidth: CGFloat) -> CGFloat {
        let available = pageWidth - 40 - labelColumnWidth - timeColumnWidth - 2 * columnGap
        return max(6, (available - CGFloat(cellCount - 1) * cellGap) / CGFloat(cellCount))
    }

    static func gridWidth(pageWidth: CGFloat) -> CGFloat {
        CGFloat(cellCount) * cellWidth(pageWidth: pageWidth) + CGFloat(cellCount - 1) * cellGap
    }
}

/// One row of a day's chronological list: the morning's wakeup (synthesized
/// from the day's sleep entry) filed among the logged entries by timestamp —
/// so it lands at the top of the morning however late it was written down.
enum DayListItem: Identifiable {
    case wakeup(Date)
    case entry(SessionEntry)

    var id: String {
        switch self {
        case .wakeup: "wakeup"
        case .entry(let entry): entry.id.uuidString
        }
    }

    var sortDate: Date {
        switch self {
        case .wakeup(let date): date
        case .entry(let entry): entry.startDate
        }
    }
}

/// Pure helpers behind the day card: which colors the twelve cells take, and
/// how a day's entries are ordered and summarized.
enum DaySummary {

    /// Stable chronological order by when each row *began*, which is the time
    /// its left column leads with — so the column reads straight down.
    ///
    /// Sorting by finish put a note written at 10:30 above the session that
    /// ran 9:00–11:00, because the session ended later. True, and unreadable:
    /// the times appeared to jump backwards. Ties fall back to the finish, and
    /// then to the original position, so the order stays stable.
    static func chronological(_ entries: [SessionEntry]) -> [SessionEntry] {
        entries.enumerated().sorted { left, right in
            if left.element.startDate != right.element.startDate {
                return left.element.startDate < right.element.startDate
            }
            if left.element.endDate != right.element.endDate {
                return left.element.endDate < right.element.endDate
            }
            return left.offset < right.offset
        }.map(\.element)
    }

    /// The day's average-bar segments, shown in its header: what the day was
    /// spent on. Sessions only — sleep has its own row.
    static func barSegments(state: AppState, dayKey: String, stats: DailyStats?,
                            isToday: Bool, now: Date) -> [BarSegment] {
        BarSegments.forDay(
            stats: stats,
            types: state.sessionTypeStore.orderedTypes,
            activeSession: isToday ? state.activeSession : nil,
            now: now
        )
    }

    /// The day's list: every entry plus the wakeup, in timestamp order.
    static func dayItems(entries: [SessionEntry], wake: Date?) -> [DayListItem] {
        var items: [DayListItem] = chronological(entries).map { .entry($0) }
        if let wake {
            let index = items.firstIndex { $0.sortDate > wake } ?? items.count
            items.insert(.wakeup(wake), at: index)
        }
        return items
    }

    /// A span's two ends in minutes from midnight. An end that lands earlier
    /// on the clock than its start crossed midnight, and clamps to the end of
    /// the day the row belongs to.
    static func daySpanMinutes(start: Date, end: Date) -> (start: Int, end: Int) {
        let startMinutes = TimeFormatting.minutesFromMidnight(of: start)
        var endMinutes = TimeFormatting.minutesFromMidnight(of: end)
        if end > start, endMinutes <= startMinutes { endMinutes = 24 * 60 }
        return (startMinutes, max(startMinutes, min(24 * 60, endMinutes)))
    }

    /// The habits row's cells: one per habit in list order, filled with the
    /// habit's own color when it was done that day.
    static func habitCells(habits: [Habit], completed: Set<String>) -> [Color?] {
        var cells = [Color?](repeating: nil, count: DaySummaryLayout.cellCount)
        for (index, habit) in habits.prefix(DaySummaryLayout.cellCount).enumerated() {
            cells[index] = completed.contains(habit.id) ? habit.color : nil
        }
        return cells
    }

    /// Everything the entry's multi-select questions answered, on one line:
    /// each group named ("Mood: Meh   •   Feelings: Tired, Stuck"), so an
    /// answer always says which question it answered. The free-text note is
    /// the only thing that goes without a label, on its own line below.
    static func answersLine(for entry: SessionEntry) -> String? {
        guard let reflection = entry.reflection else { return nil }
        var groups: [String] = []
        if let food = reflection.food {
            if !food.ingredients.isEmpty {
                groups.append("Food: " + food.ingredients.joined(separator: ", "))
            }
            if !food.before.isEmpty {
                groups.append("Before: " + food.before.joined(separator: ", "))
            }
            if !food.after.isEmpty {
                groups.append("After: " + food.after.joined(separator: ", "))
            }
        }
        if let mood = reflection.mood { groups.append("Mood: " + mood.label) }
        if !reflection.feelings.isEmpty {
            groups.append("Feelings: " + reflection.feelings.joined(separator: ", "))
        }
        if !reflection.health.isEmpty {
            groups.append("Health: " + reflection.health.joined(separator: ", "))
        }
        return groups.isEmpty ? nil : groups.joined(separator: "   •   ")
    }
}

/// A session's place in its day, drawn as a grid of thin ticks spanning 6am
/// to midnight: the ticks the session covers take its color, the rest stay
/// the dim track. The grain adapts to the width — 30-minute ticks at the
/// narrowest, 15 when there's room, 5 when there's plenty — with the ticks
/// stretching to fill the column either way.
struct DaySessionTimeline: View {
    /// The span's ends in minutes from midnight.
    let startMinutes: Int
    let endMinutes: Int
    let color: Color
    /// Day-minutes of "now" for the running session: ticks it has passed are
    /// solid, the rest of its plan is faint. nil paints the whole span solid.
    var nowMinutes: Int? = nil
    let width: CGFloat

    static let windowStartMinutes = 6 * 60
    static let windowEndMinutes = 24 * 60
    static let tickGap: CGFloat = 2
    static let minTickWidth: CGFloat = 2
    /// Finest to coarsest; the first whose ticks stay at least
    /// `minTickWidth` wide wins.
    static let tickSteps = [5, 15, 30]

    static func step(forWidth width: CGFloat) -> Int {
        for step in tickSteps {
            let count = (windowEndMinutes - windowStartMinutes) / step
            if tickWidth(forWidth: width, count: count) >= minTickWidth { return step }
        }
        return tickSteps.last ?? 30
    }

    static func tickWidth(forWidth width: CGFloat, count: Int) -> CGFloat {
        (width - CGFloat(count - 1) * tickGap) / CGFloat(count)
    }

    var body: some View {
        let step = Self.step(forWidth: width)
        let count = (Self.windowEndMinutes - Self.windowStartMinutes) / step
        let tickWidth = max(Self.minTickWidth, Self.tickWidth(forWidth: width, count: count))
        let span = Self.clampedSpan(start: startMinutes, end: endMinutes, step: step)

        HStack(spacing: Self.tickGap) {
            ForEach(0..<count, id: \.self) { index in
                RoundedRectangle(cornerRadius: min(Theme.radius, tickWidth / 2))
                    .fill(fill(tickStart: Self.windowStartMinutes + index * step, step: step,
                               spanStart: span.start, spanEnd: span.end))
                    .frame(width: tickWidth, height: DaySummaryLayout.cellHeight)
            }
        }
        .frame(width: width, height: DaySummaryLayout.cellHeight, alignment: .leading)
    }

    /// The span cropped to the window. A span that ended before the window
    /// opened would otherwise vanish; it holds the first tick instead.
    static func clampedSpan(start: Int, end: Int, step: Int) -> (start: Int, end: Int) {
        guard end > windowStartMinutes else {
            return (windowStartMinutes, windowStartMinutes + step)
        }
        let clampedStart = max(start, windowStartMinutes)
        return (clampedStart, max(clampedStart, end))
    }

    private func fill(tickStart: Int, step: Int, spanStart: Int, spanEnd: Int) -> Color {
        guard tickStart + step > spanStart, tickStart < spanEnd else { return Theme.cellEmpty }
        if let nowMinutes, tickStart >= nowMinutes {
            return color.opacity(0.4)
        }
        return color
    }
}

/// The cell-grid visualization column. `nil` cells draw as the empty track,
/// so every row shows the same frame whatever it has to say. Rows of
/// different grain pass matching widths, so they all fill the same column.
struct DayCellsGrid: View {
    let cells: [Color?]
    let cellWidth: CGFloat

    var body: some View {
        HStack(spacing: DaySummaryLayout.cellGap) {
            ForEach(cells.indices, id: \.self) { index in
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(cells[index] ?? Theme.cellEmpty)
                    .frame(width: cellWidth, height: DaySummaryLayout.cellHeight)
            }
        }
    }
}

/// A day's header — the piece that stays fixed at the top of the scroll area
/// while the day's rows slide under it, so the reader always knows which day
/// they're looking at (opaque for exactly that reason). The date spans the
/// first two columns and the day's session average bar sits in the grid
/// column, so the header reads as the day's first row. Tapping it opens or
/// shuts the day.
struct DaySummaryHeader: View {
    let date: Date
    let segments: [BarSegment]
    let pageWidth: CGFloat
    var isExpanded: Bool = true
    var onToggle: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: DaySummaryLayout.columnGap) {
            HStack(spacing: 10) {
                Text(date.formatted(.dateTime.month(.abbreviated).day()))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Text(date.formatted(.dateTime.weekday(.wide)))
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.textSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: DaySummaryLayout.labelColumnWidth + DaySummaryLayout.columnGap
                        + DaySummaryLayout.timeColumnWidth,
                   alignment: .leading)
            TypeBar(segments: segments, height: DaySummaryLayout.cellHeight)
                .frame(width: DaySummaryLayout.gridWidth(pageWidth: pageWidth))
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 20)
        .frame(height: DaySummaryLayout.headerHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background)
        .contentShape(Rectangle())
        .onTapGesture { onToggle?() }
        .help(onToggle == nil ? ""
              : (isExpanded ? "Hide this day's sessions" : "Show this day's sessions"))
    }
}

/// One day's rows: the habits and sleep lines, and — when expanded — every
/// session and entry with its answers, plus the running session highlighted.
/// Sits under a `DaySummaryHeader`, which carries the date and average bar.
struct DaySummaryCard: View {
    let state: AppState
    let dayKey: String
    let stats: DailyStats?
    let isToday: Bool
    let isExpanded: Bool
    let pageWidth: CGFloat
    var now: Date = Date()

    var body: some View {
        let cellWidth = DaySummaryLayout.cellWidth(pageWidth: pageWidth)
        // A collapsed day is just its header — the average bar there already
        // carries the headline.
        VStack(alignment: .leading, spacing: DaySummaryLayout.rowGap) {
            if isExpanded {
                habitsRow(cellWidth: cellWidth)
                    .padding(.horizontal, 20)
                sleepRow()
                    .padding(.horizontal, 20)
                ForEach(DaySummary.dayItems(entries: stats?.sessionLog ?? [], wake: wakeDate)) { item in
                    switch item {
                    case .wakeup(let wake):
                        wakeupRow(wake)
                            .padding(.horizontal, 20)
                    case .entry(let entry):
                        entryItem(entry)
                            .padding(.horizontal, 20)
                    }
                }
                if isToday, let session = state.activeSession,
                   let config = state.sessionTypeStore.displayConfig(for: session.typeId) {
                    activeRow(session: session, config: config)
                }
            }
        }
    }

    /// The width every timeline row spans — the same column the cells fill.
    private var timelineWidth: CGFloat {
        DaySummaryLayout.gridWidth(pageWidth: pageWidth)
    }

    /// When this day's sleep entry says the day started, or nil before one
    /// has been written.
    private var wakeDate: Date? {
        guard let wakeMinutes = state.sleepStore.entry(for: dayKey)?.wakeMinutes,
              let day = DayRows.date(for: dayKey) else { return nil }
        return day.addingTimeInterval(Double(wakeMinutes) * 60)
    }

    // MARK: - The three-column scaffold

    /// [what it is | when (or how much) | the visualization]. The middle
    /// column's text sits a step brighter than the answer lines below, at a
    /// medium weight.
    private func columns<Label: View, Viz: View>(
        time: String,
        @ViewBuilder label: () -> Label,
        @ViewBuilder viz: () -> Viz
    ) -> some View {
        HStack(spacing: DaySummaryLayout.columnGap) {
            label()
                .frame(width: DaySummaryLayout.labelColumnWidth, alignment: .leading)
            Text(time)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: DaySummaryLayout.timeColumnWidth, alignment: .leading)
            viz()
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    /// The first column: the row's icon and name, in its color.
    private func rowLabel(symbol: String, text: String, color: Color) -> some View {
        HStack(spacing: 7) {
            TypeIcon(symbol: symbol, size: 15)
            Text(text)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(color)
    }

    /// An answers or note line, indented to start at the time column.
    private func spanningText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 15))
            .foregroundStyle(Theme.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, DaySummaryLayout.labelColumnWidth + DaySummaryLayout.columnGap)
    }

    // MARK: - Habits and sleep

    @ViewBuilder
    private func habitsRow(cellWidth: CGFloat) -> some View {
        let habits = state.habitStore.enabledHabits
        if !habits.isEmpty {
            let done = state.habitStore.completedCount(on: dayKey)
            columns(time: "\(done)/\(habits.count)") {
                rowLabel(symbol: "face.smiling", text: "Habits", color: Theme.typePurple)
            } viz: {
                if habits.count <= DaySummaryLayout.cellCount {
                    // Capped at the Habit page's square size, so the two
                    // pages' habit cells read as the same thing.
                    DayCellsGrid(
                        cells: DaySummary.habitCells(habits: habits,
                                                     completed: state.habitStore.completions[dayKey] ?? []),
                        cellWidth: min(cellWidth, DayGridLayout.standardCell)
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    // Too many habits for one cell apiece — the grid becomes a
                    // plain progress bar in the same frame.
                    HabitProgressBar(store: state.habitStore, dateKey: dayKey,
                                     height: DaySummaryLayout.cellHeight)
                        .frame(width: DaySummaryLayout.gridWidth(pageWidth: pageWidth))
                }
            }
        }
    }

    private func sleepRow() -> some View {
        let minutes = state.sleepStore.nightDuration(forDayKey: dayKey)
        return columns(time: minutes.map(TimeFormatting.sleepHours) ?? "—") {
            rowLabel(symbol: "moon", text: "Sleep", color: Theme.nightBright)
        } viz: {
            // The night's length on the same track and grain the session
            // timelines use, filling from the left edge.
            DaySessionTimeline(
                startMinutes: DaySessionTimeline.windowStartMinutes,
                endMinutes: DaySessionTimeline.windowStartMinutes + (minutes ?? 0),
                color: minutes == nil ? Theme.cellEmpty : Theme.typeBlue,
                width: timelineWidth
            )
        }
    }

    // MARK: - Entries

    private func entryItem(_ entry: SessionEntry) -> some View {
        let config = state.sessionTypeStore.displayConfig(for: entry.category)
        return Button {
            state.editReflection(for: entry)
        } label: {
            VStack(alignment: .leading, spacing: DaySummaryLayout.entryLineGap) {
                columns(time: entry.isNote
                        ? TimeFormatting.compactClock(of: entry.startDate)
                        : TimeFormatting.compactRange(from: entry.startDate, to: entry.endDate)) {
                    entryLabel(entry, config: config)
                } viz: {
                    if !entry.isNote {
                        let span = DaySummary.daySpanMinutes(start: entry.startDate, end: entry.endDate)
                        DaySessionTimeline(startMinutes: span.start, endMinutes: span.end,
                                           color: config?.color ?? Theme.chipPressed,
                                           width: timelineWidth)
                    }
                }
                if let answers = DaySummary.answersLine(for: entry) {
                    spanningText(answers)
                }
                if let notes = entry.reflection?.trimmedNotes, !notes.isEmpty {
                    spanningText(notes)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Edit this entry")
    }

    /// What the row is: a session says its type, a meal names itself (or just
    /// "Food"), and a written entry is a "Mood" — each in its own color, the
    /// only color the row carries.
    @ViewBuilder
    private func entryLabel(_ entry: SessionEntry, config: SessionTypeConfig?) -> some View {
        if entry.isNote {
            HStack(spacing: 7) {
                TypeIcon(symbol: entry.isFood ? "drop" : "heart", size: 15)
                Text(entry.isFood ? (entry.reflection?.food?.meal ?? "Food") : "Mood")
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(entry.isFood ? Theme.food : Theme.mood)
        } else {
            HStack(spacing: 7) {
                TypeIcon(symbol: config?.icon ?? "clock", size: 15)
                Text(config?.name ?? entry.category.capitalized)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(config?.color ?? Theme.textPrimary)
        }
    }

    /// The morning's wakeup, synthesized from the day's sleep entry: the
    /// timeline shows the night it closed (midnight to waking), with the
    /// night's symptoms and thoughts beneath, the way an entry shows its
    /// answers. Tapping it opens the sleep entry for this day.
    private func wakeupRow(_ wake: Date) -> some View {
        let entry = state.sleepStore.entry(for: dayKey)
        let notes = entry?.notes.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Button {
            if let day = DayRows.date(for: dayKey) {
                state.openSleepEntry(for: day)
            }
        } label: {
            VStack(alignment: .leading, spacing: DaySummaryLayout.entryLineGap) {
                columns(time: TimeFormatting.compactClock(of: wake)) {
                    HStack(spacing: 7) {
                        TypeIcon(symbol: "sun.max", size: 15)
                        Text("Wakeup")
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Theme.morningBright)
                } viz: {
                    DaySessionTimeline(startMinutes: 0,
                                       endMinutes: TimeFormatting.minutesFromMidnight(of: wake),
                                       color: Theme.morningBright.opacity(0.75),
                                       width: timelineWidth)
                }
                if let symptoms = entry?.symptoms, !symptoms.isEmpty {
                    spanningText("Symptoms: " + symptoms.joined(separator: ", "))
                }
                if !notes.isEmpty {
                    spanningText(notes)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Edit this day's sleep")
    }

    /// The running session, highlighted at the bottom of today's list. Its
    /// time column is still open — the row says so rather than inventing an
    /// end. The timeline shows the stretch of day it plans to occupy, filling
    /// in as it elapses.
    private func activeRow(session: Session, config: SessionTypeConfig) -> some View {
        let span = DaySummary.daySpanMinutes(start: session.startDate, end: session.targetEndDate)
        return columns(time: "…") {
            HStack(spacing: 7) {
                TypeIcon(symbol: config.icon, size: 15)
                Text(config.name)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(config.color)
        } viz: {
            DaySessionTimeline(startMinutes: span.start, endMinutes: span.end,
                               color: config.color,
                               nowMinutes: TimeFormatting.minutesFromMidnight(of: now),
                               width: timelineWidth)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(config.color.opacity(0.12))
    }
}

/// The habits row's fallback when there are more habits than grid cells: a
/// progress bar of that day's completed habits out of the total. No label —
/// the detail column already carries the count.
struct HabitProgressBar: View {
    let store: HabitStore
    let dateKey: String
    let height: CGFloat

    var body: some View {
        let total = store.enabledHabits.count
        let done = store.completedCount(on: dateKey)
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(Theme.cellEmpty)
                if total > 0, done > 0 {
                    RoundedRectangle(cornerRadius: Theme.radius)
                        .fill(Self.color(done: done, total: total))
                        .frame(width: max(4, CGFloat(done) / CGFloat(total) * geo.size.width))
                }
            }
        }
        .frame(height: height)
        .help("\(done) of \(total) habits")
    }

    /// Every habit done is on target, two thirds or better is a warning,
    /// anything less is off target.
    static func color(done: Int, total: Int) -> Color {
        guard total > 0 else { return Theme.cellEmpty }
        if done >= total { return Theme.statusGood }
        return Double(done) / Double(total) >= 2.0 / 3 ? Theme.statusWarn : Theme.statusBad
    }
}

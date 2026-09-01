import SwiftUI

/// Shared geometry for the day cards on the Day page: full-width stacked
/// rows — a heading line, a 24-hour timeline grid, and detail lines — under
/// a day header that carries the whole day's timeline and progress bars.
enum DaySummaryLayout {
    /// The timeline grids' tick height.
    static let cellHeight: CGFloat = 21
    /// The Day column stops growing here; the dividers and the active
    /// session's highlight still bleed to the window edge.
    static let maxContentWidth: CGFloat = 800
    /// Between an expanded day's rows.
    static let rowGap: CGFloat = 18
    /// Air each row carries above and below its own content, on top of the
    /// gap — inside the row, so its tap target grows with it.
    static let rowPad: CGFloat = 5
    /// Between the lines inside one entry (its heading, timeline, answers).
    static let entryLineGap: CGFloat = 5
    /// Open or shut, a day gets the same air at both edges: the header's own
    /// vertical padding above, and the same again under its last row.
    static let dayEdgePad: CGFloat = 30
    /// The header's date-and-stats line.
    static let dateRowHeight: CGFloat = 22
    /// The line's fixed columns — date, then the two stats — so stacked day
    /// headers read as aligned columns instead of drifting with each label's
    /// own width. The stats sit together at the far right of the line, with
    /// the date and its weekday at the left.
    static let dateColumnWidth: CGFloat = 62
    /// Between the date and its weekday: tighter than the line's own spacing,
    /// so the two read as one date rather than two columns.
    static let weekdayGap: CGFloat = 7
    static let sleepStatColumnWidth: CGFloat = 82
    static let habitsStatColumnWidth: CGFloat = 62
    /// Between that line and the day timeline under it.
    static let headerLineGap: CGFloat = 12
    /// The day header's fixed height — fixed so the sticky-header math never
    /// has to measure it. A collapsed day's header carries the whole-day
    /// timeline; an expanded day hides it (the rows below tell the story
    /// span by span), so its header is just the padded date line.
    static func headerHeight(isExpanded: Bool) -> CGFloat {
        isExpanded
            ? dayEdgePad + dateRowHeight + dayEdgePad
            : dayEdgePad + dateRowHeight + headerLineGap + cellHeight + dayEdgePad
    }

    /// Everything spans the page minus the 20pt side gutters, up to the cap.
    static func contentWidth(pageWidth: CGFloat) -> CGFloat {
        max(120, min(pageWidth, maxContentWidth) - 40)
    }
}

/// One row of a day's chronological list: the logged entries, plus the two
/// ends of the night synthesized from sleep entries — the morning's wakeup
/// from the day's own entry, and the evening's bedtime credited back
/// retroactively by the NEXT day's entry once that morning is logged.
enum DayListItem: Identifiable {
    case wakeup(Date)
    case bedtime(Date)
    case entry(SessionEntry)

    var id: String {
        switch self {
        case .wakeup: "wakeup"
        case .bedtime: "bedtime"
        case .entry(let entry): entry.id.uuidString
        }
    }

    var sortDate: Date {
        switch self {
        case .wakeup(let date): date
        case .bedtime(let date): date
        case .entry(let entry): entry.startDate
        }
    }
}

/// What the day header shows besides the date: the whole day's timeline
/// colors and the sleep / habits stat labels.
struct DayHeaderModel {
    /// One color per five-minute block of the day, nil where nothing happened.
    var blockColors: [Color?]
    var sleepLabel: String
    /// Nil when no habits are enabled — the stat hides.
    var habitsLabel: String?
}

/// Pure helpers behind the day card: what the header's timeline and bars
/// show, and how a day's entries are ordered and summarized.
enum DaySummary {

    /// Stable chronological order by when each row *began*, which is the time
    /// its heading leads with — so the times read straight down.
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

    /// The day header's model: the full day mapped onto five-minute block
    /// colors (sessions in their type colors, sleep in blue, the running
    /// session painted up to now), and the sleep / habits totals as compact
    /// stat labels.
    static func header(state: AppState, dayKey: String, stats: DailyStats?,
                       isToday: Bool, now: Date) -> DayHeaderModel {
        var blockColors = [Color?](repeating: nil, count: DayTimeline.blocksPerDay)
        if let day = DayRows.date(for: dayKey) {
            let blocks = DayTimeline.blockTypes(
                for: day,
                log: stats?.sessionLog ?? [],
                activeSession: (isToday ? state.activeSession : nil)
                    .map { ($0.typeId, $0.startDate) },
                sleepIntervals: state.sleepStore.intervals(forDayKey: dayKey),
                now: now
            )
            blockColors = blocks.map { typeId -> Color? in
                guard let typeId else { return nil }
                if typeId == DayTimeline.sleepTypeId { return Theme.typeBlue }
                return state.sessionTypeStore.displayConfig(for: typeId)?.color ?? Theme.chipPressed
            }
        }
        let night = state.sleepStore.nightDuration(forDayKey: dayKey)
        let habits = state.habitStore.enabledHabits
        let done = state.habitStore.completedCount(on: dayKey)
        return DayHeaderModel(
            blockColors: blockColors,
            sleepLabel: night.map(TimeFormatting.sleepHours) ?? "—",
            habitsLabel: habits.isEmpty ? nil : "\(done)/\(habits.count)"
        )
    }

    /// The day's list: every entry plus the night's two ends, in timestamp
    /// order — the wakeup at the top of the morning, the bedtime down where
    /// the evening closed.
    static func dayItems(entries: [SessionEntry], wake: Date?, bed: Date? = nil) -> [DayListItem] {
        var items: [DayListItem] = chronological(entries).map { .entry($0) }
        if let wake {
            let index = items.firstIndex { $0.sortDate > wake } ?? items.count
            items.insert(.wakeup(wake), at: index)
        }
        if let bed {
            let index = items.firstIndex { $0.sortDate > bed } ?? items.count
            items.insert(.bedtime(bed), at: index)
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

    /// Everything the entry's questions answered, one line per question, each
    /// named ("Before: Hungry" over "After: Tired"), so an answer always says
    /// which question it answered. The free-text note is the only thing that
    /// goes without a label, on its own line below.
    static func answerLines(for entry: SessionEntry) -> [String] {
        guard let reflection = entry.reflection else { return [] }
        var lines: [String] = []
        if let food = reflection.food {
            if !food.ingredients.isEmpty {
                lines.append("Food: " + food.ingredients.joined(separator: ", "))
            }
            if !food.before.isEmpty {
                lines.append("Before: " + food.before.joined(separator: ", "))
            }
            if !food.after.isEmpty {
                lines.append("After: " + food.after.joined(separator: ", "))
            }
        }
        if let mood = reflection.mood { lines.append("Mood: " + mood.label) }
        if !reflection.feelings.isEmpty {
            lines.append("Feelings: " + reflection.feelings.joined(separator: ", "))
        }
        if !reflection.health.isEmpty {
            lines.append("Health: " + reflection.health.joined(separator: ", "))
        }
        return lines
    }
}

/// A session's place in its day, drawn as a grid of thin ticks spanning the
/// full 24 hours, midnight to midnight: the ticks the session covers take its
/// color, the rest stay the dim track. The grain adapts to the width —
/// 30-minute ticks at the narrowest, 15 when there's room, 5 when there's
/// plenty — with the ticks stretching to fill the column either way.
struct DaySessionTimeline: View {
    /// The span's ends in minutes from midnight.
    let startMinutes: Int
    let endMinutes: Int
    let color: Color
    /// Day-minutes of "now" for the running session: ticks it has passed are
    /// solid, the rest of its plan is faint. nil paints the whole span solid.
    var nowMinutes: Int? = nil
    let width: CGFloat

    static let windowStartMinutes = 0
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

    /// The span cropped to the window. A zero-length span (a wakeup logged at
    /// midnight) would otherwise vanish; it holds the first tick instead.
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

/// The whole day on one timeline grid: every tick takes the color of what
/// covered most of it — sessions, sleep, the running session — on the same
/// 24-hour axis and adaptive grain as the per-session timelines below it.
struct DayBlocksTimeline: View {
    /// One color per five-minute block, nil where nothing happened.
    let blockColors: [Color?]
    let width: CGFloat

    var body: some View {
        let step = DaySessionTimeline.step(forWidth: width)
        let count = (DaySessionTimeline.windowEndMinutes - DaySessionTimeline.windowStartMinutes) / step
        let tickWidth = max(DaySessionTimeline.minTickWidth,
                            DaySessionTimeline.tickWidth(forWidth: width, count: count))
        let ticks = DayTimeline.tickValues(
            blocks: blockColors,
            blocksPerTick: step / Int(DayTimeline.blockSeconds / 60)
        )

        HStack(spacing: DaySessionTimeline.tickGap) {
            ForEach(ticks.indices, id: \.self) { index in
                RoundedRectangle(cornerRadius: min(Theme.radius, tickWidth / 2))
                    .fill(ticks[index] ?? Theme.cellEmpty)
                    .frame(width: tickWidth, height: DaySummaryLayout.cellHeight)
            }
        }
        .frame(width: width, height: DaySummaryLayout.cellHeight, alignment: .leading)
    }
}

/// A day's header — the piece that stays fixed at the top of the scroll area
/// while the day's rows slide under it, so the reader always knows which day
/// they're looking at (opaque for exactly that reason). One line carries the
/// date and the sleep / habits stats in fixed columns; a collapsed day adds
/// the whole day's timeline under it — everything it has to say — while an
/// expanded day drops it and lets its rows tell the story span by span.
/// Tapping the header opens or shuts the day.
struct DaySummaryHeader: View {
    let date: Date
    let header: DayHeaderModel
    let pageWidth: CGFloat
    var isToday: Bool = false
    var isExpanded: Bool = true
    var onToggle: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                // The day being lived says so, and says nothing else: "Today"
                // stands in for both its date and its weekday.
                if isToday {
                    Text("Today")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                } else {
                    HStack(spacing: DaySummaryLayout.weekdayGap) {
                        Text(date.formatted(.dateTime.month(.abbreviated).day()))
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: DaySummaryLayout.dateColumnWidth, alignment: .leading)
                        Text(date.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer(minLength: 12)
                // Fixed columns of their own, so the stats line up down the
                // page and the right edge doesn't shift with the figures.
                stat(icon: "moon", label: header.sleepLabel)
                    .frame(width: DaySummaryLayout.sleepStatColumnWidth, alignment: .leading)
                if let habitsLabel = header.habitsLabel {
                    stat(icon: "face.smiling", label: habitsLabel)
                        .frame(width: DaySummaryLayout.habitsStatColumnWidth, alignment: .leading)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(height: DaySummaryLayout.dateRowHeight)
            if !isExpanded {
                DayBlocksTimeline(blockColors: header.blockColors,
                                  width: DaySummaryLayout.contentWidth(pageWidth: pageWidth))
                    .padding(.top, DaySummaryLayout.headerLineGap)
            }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: DaySummaryLayout.maxContentWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.vertical, DaySummaryLayout.dayEdgePad)
        .frame(height: DaySummaryLayout.headerHeight(isExpanded: isExpanded))
        .background(Theme.background)
        .contentShape(Rectangle())
        .onTapGesture { onToggle?() }
        .help(onToggle == nil ? ""
              : (isExpanded ? "Hide this day's sessions" : "Show this day's sessions"))
    }

    /// One quiet stat beside the date: its icon and figure, both a step
    /// dimmer than the weekday.
    private func stat(icon: String, label: String) -> some View {
        HStack(spacing: 7) {
            TypeIcon(symbol: icon, size: 14)
            Text(label)
                .font(.system(size: 15, weight: .semibold))
        }
        .foregroundStyle(Theme.textSecondary)
    }
}

/// One day's rows — when expanded, the chronological list: the night's two
/// ends, every session and entry with its answers, and the running session
/// highlighted. Sits under a `DaySummaryHeader`, which carries the date, the
/// day's timeline and the progress bars (a collapsed day is only the header).
struct DaySummaryCard: View {
    let state: AppState
    let dayKey: String
    let stats: DailyStats?
    let isToday: Bool
    let isExpanded: Bool
    let pageWidth: CGFloat
    var now: Date = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: DaySummaryLayout.rowGap) {
            if isExpanded {
                ForEach(DaySummary.dayItems(entries: stats?.sessionLog ?? [],
                                            wake: wakeDate, bed: bedDate)) { item in
                    switch item {
                    case .wakeup(let wake):
                        capped { wakeupRow(wake) }
                    case .bedtime(let bed):
                        capped { bedtimeRow(bed) }
                    case .entry(let entry):
                        capped { entryItem(entry) }
                    }
                }
                if isToday, let session = state.activeSession,
                   let config = state.sessionTypeStore.displayConfig(for: session.typeId) {
                    activeRow(session: session, config: config)
                }
            }
        }
    }

    /// Fits a row into the Day column: gutters, the width cap, and centering
    /// in whatever window is left over.
    private func capped<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 20)
            .frame(maxWidth: DaySummaryLayout.maxContentWidth)
            .frame(maxWidth: .infinity)
    }

    /// The width every timeline row spans.
    private var timelineWidth: CGFloat {
        DaySummaryLayout.contentWidth(pageWidth: pageWidth)
    }

    /// When this day's sleep entry says the day started, or nil before one
    /// has been written.
    private var wakeDate: Date? {
        guard let wakeMinutes = state.sleepStore.entry(for: dayKey)?.wakeMinutes,
              let day = DayRows.date(for: dayKey) else { return nil }
        return day.addingTimeInterval(Double(wakeMinutes) * 60)
    }

    /// When this day ended in sleep — credited back retroactively by the NEXT
    /// day's entry, so it appears once that morning is logged.
    private var bedDate: Date? {
        guard let retro = state.sleepStore.retroBedtime(forDayKey: dayKey),
              let day = DayRows.date(for: dayKey) else { return nil }
        return day.addingTimeInterval(Double(retro.minutes) * 60)
    }

    // MARK: - The row scaffold

    /// A row's first line: what it is on the left, when it happened on the
    /// right edge.
    private func rowHeading<Label: View>(
        time: String,
        @ViewBuilder label: () -> Label
    ) -> some View {
        HStack(spacing: 12) {
            label()
            Spacer(minLength: 8)
            Text(time)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.8))
                .lineLimit(1)
        }
    }

    /// What the row is: its icon and name, in its color.
    private func rowLabel(symbol: String, text: String, color: Color) -> some View {
        HStack(spacing: 7) {
            TypeIcon(symbol: symbol, size: 15)
            Text(text)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(color)
    }

    /// An answer or note line under the timeline.
    private func detailText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 15))
            .foregroundStyle(Theme.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Entries

    private func entryItem(_ entry: SessionEntry) -> some View {
        let config = state.sessionTypeStore.displayConfig(for: entry.category)
        let answers = DaySummary.answerLines(for: entry)
        return Button {
            state.editReflection(for: entry)
        } label: {
            VStack(alignment: .leading, spacing: DaySummaryLayout.entryLineGap) {
                rowHeading(time: entry.isNote
                           ? TimeFormatting.compactClock(of: entry.startDate)
                           : TimeFormatting.compactRange(from: entry.startDate, to: entry.endDate)) {
                    entryLabel(entry, config: config)
                }
                if !entry.isNote {
                    let span = DaySummary.daySpanMinutes(start: entry.startDate, end: entry.endDate)
                    DaySessionTimeline(startMinutes: span.start, endMinutes: span.end,
                                       color: config?.color ?? Theme.chipPressed,
                                       width: timelineWidth)
                }
                ForEach(answers.indices, id: \.self) { index in
                    detailText(answers[index])
                }
                if let notes = entry.reflection?.trimmedNotes, !notes.isEmpty {
                    detailText(notes)
                }
            }
            .padding(.vertical, DaySummaryLayout.rowPad)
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
            rowLabel(symbol: entry.isFood ? "drop" : "heart",
                     text: entry.isFood ? (entry.reflection?.food?.meal ?? "Food") : "Mood",
                     color: entry.isFood ? Theme.food : Theme.mood)
        } else {
            rowLabel(symbol: config?.icon ?? "clock",
                     text: config?.name ?? entry.category.capitalized,
                     color: config?.color ?? Theme.textPrimary)
        }
    }

    /// The morning's wakeup, synthesized from the day's sleep entry: the
    /// night it closed (midnight to waking) on the timeline, with the night's
    /// symptoms and thoughts beneath, the way an entry shows its answers.
    /// Tapping it opens the sleep entry for this day.
    private func wakeupRow(_ wake: Date) -> some View {
        let entry = state.sleepStore.entry(for: dayKey)
        let notes = entry?.notes.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Button {
            if let day = DayRows.date(for: dayKey) {
                state.openSleepEntry(for: day)
            }
        } label: {
            VStack(alignment: .leading, spacing: DaySummaryLayout.entryLineGap) {
                rowHeading(time: "awake " + TimeFormatting.compactClock(of: wake)) {
                    rowLabel(symbol: "moon", text: "Sleep", color: Theme.nightBright)
                }
                DaySessionTimeline(startMinutes: 0,
                                   endMinutes: TimeFormatting.minutesFromMidnight(of: wake),
                                   color: Theme.typeBlue,
                                   width: timelineWidth)
                if let symptoms = entry?.symptoms, !symptoms.isEmpty {
                    detailText("Symptoms: " + symptoms.joined(separator: ", "))
                }
                if !notes.isEmpty {
                    detailText(notes)
                }
            }
            .padding(.vertical, DaySummaryLayout.rowPad)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Edit this day's sleep")
    }

    /// The evening's bedtime, credited back by the following day's sleep
    /// entry: bed to midnight on the timeline. Tapping it opens the entry it
    /// came from — the next morning's.
    private func bedtimeRow(_ bed: Date) -> some View {
        Button {
            if let retro = state.sleepStore.retroBedtime(forDayKey: dayKey),
               let nextDay = DayRows.date(for: retro.entryDayKey) {
                state.openSleepEntry(for: nextDay)
            }
        } label: {
            VStack(alignment: .leading, spacing: DaySummaryLayout.entryLineGap) {
                rowHeading(time: "asleep " + TimeFormatting.compactClock(of: bed)) {
                    rowLabel(symbol: "moon", text: "Sleep", color: Theme.nightBright)
                }
                DaySessionTimeline(startMinutes: TimeFormatting.minutesFromMidnight(of: bed),
                                   endMinutes: 24 * 60,
                                   color: Theme.typeBlue,
                                   width: timelineWidth)
            }
            .padding(.vertical, DaySummaryLayout.rowPad)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Edit the night this bedtime began")
    }

    /// The running session, highlighted at the bottom of today's list. Its
    /// time is still open — the row says so rather than inventing an end. The
    /// timeline shows the stretch of day it plans to occupy, filling in as it
    /// elapses.
    private func activeRow(session: Session, config: SessionTypeConfig) -> some View {
        let span = DaySummary.daySpanMinutes(start: session.startDate, end: session.targetEndDate)
        // The highlight bleeds to the window edge; only the content is capped.
        return capped {
            VStack(alignment: .leading, spacing: DaySummaryLayout.entryLineGap) {
                rowHeading(time: "…") {
                    rowLabel(symbol: config.icon, text: config.name, color: config.color)
                }
                DaySessionTimeline(startMinutes: span.start, endMinutes: span.end,
                                   color: config.color,
                                   nowMinutes: TimeFormatting.minutesFromMidnight(of: now),
                                   width: timelineWidth)
            }
        }
        .padding(.vertical, 10)
        .background(config.color.opacity(0.12))
    }
}

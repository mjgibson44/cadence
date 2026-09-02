import SwiftUI

/// Geometry shared by the pages and sheets that read as one column: the
/// entry sheets, the Week cards, and the timeline grids they draw.
enum DaySummaryLayout {
    /// The timeline grids' tick height.
    static let cellHeight: CGFloat = 21
    /// The column stops growing here; dividers still bleed to the window edge.
    static let maxContentWidth: CGFloat = 800
    /// Air a card keeps at both its edges.
    static let dayEdgePad: CGFloat = 30
    /// Between a date and its weekday: tighter than a line's own spacing, so
    /// the two read as one date rather than two columns.
    static let weekdayGap: CGFloat = 7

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

/// What a row is: its icon, the name it goes by, and the one colour it
/// carries. A session says its type, a meal names itself (or just "Food"),
/// and a written entry is a "Mood".
struct EntryKind: Equatable {
    let icon: String
    let name: String
    let color: Color
}

/// Pure helpers behind the day's views: what its grid is painted with, and
/// how its entries are ordered and summarized.
enum DaySummary {

    /// The kind of row an entry draws as. Shared by the Day list and the
    /// search results, so a hit looks like the row it came from.
    static func kind(of entry: SessionEntry, types: SessionTypeStore) -> EntryKind {
        guard !entry.isNote else {
            return entry.isFood
                ? EntryKind(icon: "drop", name: entry.reflection?.food?.meal ?? "Food", color: Theme.food)
                : EntryKind(icon: "heart", name: "Mood", color: Theme.mood)
        }
        let config = types.displayConfig(for: entry.category)
        return EntryKind(icon: config?.icon ?? "clock",
                         name: config?.name ?? entry.category.capitalized,
                         color: config?.color ?? Theme.textPrimary)
    }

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

    /// The day mapped onto five-minute block colors: sessions in their type
    /// colors, sleep in blue, the running session painted up to now. What the
    /// Week card's day rows draw.
    static func blockColors(state: AppState, dayKey: String, stats: DailyStats?,
                            isToday: Bool, now: Date) -> [Color?] {
        guard let day = DayRows.date(for: dayKey) else {
            return [Color?](repeating: nil, count: DayTimeline.blocksPerDay)
        }
        return actualBlocks(state: state, day: day, dayKey: dayKey, stats: stats,
                            isToday: isToday, now: now)
            .map { $0.map { color(for: $0, state: state) } }
    }

    /// What the Day page's hour grid paints, at the grain it is drawing —
    /// one color per cell, nil where the day has nothing to say. Three layers,
    /// in order of authority: what actually happened, what the running session
    /// still plans to cover (its own color, dimmed), and the meetings the day
    /// hasn't reached yet (a flat grey placeholder).
    ///
    /// A meeting therefore fades away cell by cell as it is lived through or
    /// worked over, rather than vanishing whole.
    static func gridColors(state: AppState, day: Date, stats: DailyStats?,
                           isToday: Bool, cellsPerHour: Int, now: Date) -> [Color?] {
        let dayKey = DayRows.key(for: day)
        let actual = actualBlocks(state: state, day: day, dayKey: dayKey, stats: stats,
                                  isToday: isToday, now: now)

        var projected = [String?](repeating: nil, count: DayTimeline.blocksPerDay)
        if isToday, let session = state.activeSession {
            projected = DayTimeline.projectedBlocks(
                for: day, session: (session.typeId, session.targetEndDate),
                actual: actual, now: now
            )
        }

        // Only today has meetings to preview: the calendar is read a day at a
        // time, and a past day's are history the log already answers for.
        let preview = isToday
            ? DayTimeline.calendarPreview(for: day, events: state.calendarService.todayEventSpans(),
                                          actual: actual, projected: projected, now: now)
            : DayTimeline.CalendarPreview.empty

        let colors: [Color?] = (0..<DayTimeline.blocksPerDay).map { index in
            if let typeId = actual[index] { return color(for: typeId, state: state) }
            if let typeId = projected[index] { return color(for: typeId, state: state).opacity(0.4) }
            if preview.blocks[index] { return Theme.cellCalendar }
            return nil
        }
        // A cell covers several blocks at the coarse grain; `tickValues`
        // hands it to whichever of them covered the most of it.
        return DayTimeline.tickValues(blocks: colors,
                                      blocksPerTick: 12 / max(1, cellsPerHour))
    }

    /// The day's blocks as type ids: the log, the running session up to now,
    /// and sleep filling whatever no session claimed.
    private static func actualBlocks(state: AppState, day: Date, dayKey: String,
                                     stats: DailyStats?, isToday: Bool, now: Date) -> [String?] {
        DayTimeline.blockTypes(
            for: day,
            log: stats?.sessionLog ?? [],
            activeSession: (isToday ? state.activeSession : nil).map { ($0.typeId, $0.startDate) },
            sleepIntervals: state.sleepStore.intervals(forDayKey: dayKey),
            now: now
        )
    }

    /// A block's type id in the color it is drawn with — sleep is blue, a
    /// type wears its own, and a type since deleted falls back to the track.
    private static func color(for typeId: String, state: AppState) -> Color {
        if typeId == DayTimeline.sleepTypeId { return Theme.typeBlue }
        return state.sessionTypeStore.displayConfig(for: typeId)?.color ?? Theme.chipPressed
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

/// The grain of the horizontal timeline strips: how fine a slice one tick
/// covers, and how wide it draws, for a strip of a given width. The strips
/// stretch to fill their column either way — 30-minute ticks at the
/// narrowest, 15 when there's room, 5 when there's plenty.
enum TimelineGrain {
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
}

/// A whole day on one horizontal grid, midnight to midnight: every tick takes
/// the color of what covered most of it — sessions, sleep, the running
/// session. One row of a Week or Month card.
struct DayBlocksTimeline: View {
    /// One color per five-minute block, nil where nothing happened.
    let blockColors: [Color?]
    let width: CGFloat
    /// Minutes from midnight of "now", on the day this row is: the tick the
    /// clock is inside wears the ring. nil on every other day.
    var nowMinutes: Int? = nil

    var body: some View {
        let step = TimelineGrain.step(forWidth: width)
        let count = (TimelineGrain.windowEndMinutes - TimelineGrain.windowStartMinutes) / step
        let tickWidth = max(TimelineGrain.minTickWidth,
                            TimelineGrain.tickWidth(forWidth: width, count: count))
        let ticks = DayTimeline.tickValues(
            blocks: blockColors,
            blocksPerTick: step / Int(DayTimeline.blockSeconds / 60)
        )
        let nowTick = nowMinutes.map { min(count - 1, max(0, $0 / step)) }

        HStack(spacing: TimelineGrain.tickGap) {
            ForEach(ticks.indices, id: \.self) { index in
                RoundedRectangle(cornerRadius: min(Theme.radius, tickWidth / 2))
                    .fill(ticks[index] ?? Theme.cellEmpty)
                    .frame(width: tickWidth, height: DaySummaryLayout.cellHeight)
                    .nowRing(index == nowTick)
            }
        }
        .frame(width: width, height: DaySummaryLayout.cellHeight, alignment: .leading)
    }
}

extension View {
    /// The ring that marks the cell the clock is inside — drawn outside the
    /// cell rather than over it, so the colour underneath still reads. Sized
    /// to sit inside the gap to its neighbours.
    func nowRing(_ isNow: Bool) -> some View {
        overlay {
            if isNow {
                RoundedRectangle(cornerRadius: Theme.radius + 1)
                    .stroke(Color.white, lineWidth: 1.5)
                    .padding(-1.5)
            }
        }
    }
}

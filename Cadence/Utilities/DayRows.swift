import Foundation

/// One row in the Week / Habit / Sleep lists: a calendar day with the labels
/// the right-hand column shows ("21 T") and month-divider metadata.
struct DayRow: Identifiable, Equatable {
    let date: Date
    let key: String // yyyy-MM-dd
    let dayNumber: Int
    let weekdayLetter: String
    let isFirstOfMonth: Bool
    /// Monday — where the Month card breaks its day rows into weeks.
    let startsWeek: Bool
    let monthLabel: String // "AUG"
    let isToday: Bool

    var id: String { key }
}

enum DayRows {
    // The conversion itself lives in `Shared/DayKeys.swift`, which the widget
    // extension compiles too; these stay so the call sites don't all move.
    static func key(for date: Date) -> String { DayKey.key(for: date) }

    static func date(for key: String) -> Date? { DayKey.date(for: key) }

    private static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM"
        return formatter
    }()

    /// One day's row. `day` is expected to be a midnight already; the Week
    /// page builds rows for days a plain range wouldn't reach (the rest of the
    /// week after today), which is why this is separate from `rows(from:)`.
    static func row(for day: Date, today: Date = Date()) -> DayRow {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.day, .weekday], from: day)
        return DayRow(
            date: day,
            key: key(for: day),
            dayNumber: components.day ?? 1,
            weekdayLetter: calendar.veryShortWeekdaySymbols[(components.weekday ?? 1) - 1],
            isFirstOfMonth: components.day == 1,
            // Calendar's weekday is 1 = Sunday, so Monday is 2.
            startsWeek: components.weekday == 2,
            monthLabel: monthFormatter.string(from: day).uppercased(),
            isToday: day == calendar.startOfDay(for: today)
        )
    }

    /// Chronological rows from `earliest` (or `minimumDays` back, whichever is
    /// older) through today. Oldest first so today sits at the bottom.
    static func rows(from earliest: Date?, minimumDays: Int = 14, today: Date = Date()) -> [DayRow] {
        let calendar = Calendar.current
        let end = calendar.startOfDay(for: today)
        let fallbackStart = calendar.date(byAdding: .day, value: -(minimumDays - 1), to: end)!
        var start = fallbackStart
        if let earliest {
            start = min(calendar.startOfDay(for: earliest), fallbackStart)
        }

        var rows: [DayRow] = []
        var day = start
        while day <= end {
            rows.append(row(for: day, today: today))
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        return rows
    }
}

/// Maps a day's session log onto the Day grid's 288 five-minute blocks.
enum DayTimeline {
    static let blockSeconds: TimeInterval = 5 * 60
    static let blocksPerDay = 288
    /// Pseudo type id for blocks filled from sleep data rather than sessions.
    static let sleepTypeId = "sleep"

    /// The winning typeId per block, or nil when no type covered the majority
    /// (> 50%) of that block. `activeSession` paints the in-progress session.
    /// Sleep intervals fill only blocks no session claimed.
    static func blockTypes(
        for day: Date,
        log: [SessionEntry],
        activeSession: (typeId: String, startDate: Date)?,
        sleepIntervals: [(startMinute: Int, endMinute: Int)] = [],
        now: Date = Date()
    ) -> [String?] {
        let dayStart = Calendar.current.startOfDay(for: day)
        // Notes are moments, not spans, and have no type to paint with.
        var intervals: [(typeId: String, start: Date, end: Date)] = log
            .filter { !$0.isNote }
            .map { ($0.category, $0.startDate, $0.endDate) }
        if let active = activeSession, now > active.startDate {
            intervals.append((active.typeId, active.startDate, now))
        }

        var blocks = [String?](repeating: nil, count: blocksPerDay)

        if !intervals.isEmpty {
            for index in 0..<blocksPerDay {
                let blockStart = dayStart.addingTimeInterval(Double(index) * blockSeconds)
                let blockEnd = blockStart.addingTimeInterval(blockSeconds)
                var overlap: [String: TimeInterval] = [:]
                for interval in intervals {
                    let seconds = min(interval.end, blockEnd).timeIntervalSince(max(interval.start, blockStart))
                    if seconds > 0 {
                        overlap[interval.typeId, default: 0] += seconds
                    }
                }
                if let winner = overlap.max(by: { $0.value < $1.value }),
                   winner.value > blockSeconds / 2 {
                    blocks[index] = winner.key
                }
            }
        }

        let blockMinutes = Int(blockSeconds / 60)
        for interval in sleepIntervals {
            for index in 0..<blocksPerDay where blocks[index] == nil {
                let blockStart = index * blockMinutes
                let overlap = min(interval.endMinute, blockStart + blockMinutes) - max(interval.startMinute, blockStart)
                if Double(overlap) > Double(blockMinutes) / 2 {
                    blocks[index] = sleepTypeId
                }
            }
        }
        return blocks
    }

    /// Coarsens the 288 five-minute blocks into ticks of `blocksPerTick`
    /// blocks each: a tick takes whichever value covers the most of its
    /// blocks (a tie keeps whichever reached that coverage first), so a short
    /// session still claims the tick it lives in rather than vanishing at a
    /// coarse grain. Empty blocks don't vote — only an entirely empty tick
    /// stays nil.
    static func tickValues<T: Hashable>(blocks: [T?], blocksPerTick: Int) -> [T?] {
        guard blocksPerTick > 1 else { return blocks }
        var ticks: [T?] = []
        ticks.reserveCapacity(blocks.count / blocksPerTick)
        var start = 0
        while start + blocksPerTick <= blocks.count {
            var counts: [T: Int] = [:]
            var winner: T?
            for value in blocks[start..<(start + blocksPerTick)] {
                guard let value else { continue }
                let count = counts[value, default: 0] + 1
                counts[value] = count
                if count > (winner.flatMap { counts[$0] } ?? 0) {
                    winner = value
                }
            }
            ticks.append(winner)
            start += blocksPerTick
        }
        return ticks
    }

    struct TimelineSegment: Equatable {
        let typeId: String
        let start: Int
        let length: Int
    }

    /// The Week timeline's fixed clock window: 6:00am → midnight. Cropping
    /// the (mostly asleep) small hours gives the awake day more horizontal
    /// resolution while keeping one shared axis, so clock times still align
    /// vertically across rows. Sleep that intrudes (before wake, after an
    /// early bedtime) still draws inside the window.
    static let weekTimelineBlocks = (6 * 12)..<blocksPerDay

    /// Merges the per-block types into contiguous runs — the Week timeline
    /// draws each run as one proportional segment on a 24h axis.
    static func segments(from blocks: [String?]) -> [TimelineSegment] {
        var result: [TimelineSegment] = []
        var index = 0
        while index < blocks.count {
            guard let typeId = blocks[index] else {
                index += 1
                continue
            }
            var end = index + 1
            while end < blocks.count, blocks[end] == typeId {
                end += 1
            }
            result.append(TimelineSegment(typeId: typeId, start: index, length: end - index))
            index = end
        }
        return result
    }

    /// One calendar event as the grid needs it: when, and what kind.
    struct CalendarSpan: Equatable {
        var start: Date
        var end: Date
        var kind: CalendarEventKind = .meeting
    }

    /// The upcoming calendar events painted onto the grid as a faint
    /// placeholder: `kinds` holds, for each five-minute block an event is due
    /// to cover, what kind of event it is, and `iconBlocks` the first block of
    /// each contiguous run, which carries the calendar icon.
    struct CalendarPreview: Equatable {
        var kinds: [CalendarEventKind?]
        var iconBlocks: Set<Int>

        /// Whether each block has an event to preview at all.
        var blocks: [Bool] { kinds.map { $0 != nil } }

        static let empty = CalendarPreview(
            kinds: [CalendarEventKind?](repeating: nil, count: DayTimeline.blocksPerDay),
            iconBlocks: []
        )
    }

    /// Where today's remaining meetings are due to land, so the day ahead is
    /// visible before anything has been logged into it. The placeholder only
    /// ever covers empty future blocks: everything before `now` is history the
    /// grid already answers for, and a block a real session claimed says what
    /// actually happened, so it keeps its colour. A meeting therefore fades
    /// away block by block as it is lived through or worked over, rather than
    /// vanishing whole.
    static func calendarPreview(
        for day: Date,
        events: [CalendarSpan],
        actual: [String?],
        projected: [String?] = [],
        now: Date = Date()
    ) -> CalendarPreview {
        let dayStart = Calendar.current.startOfDay(for: day)
        var preview = CalendarPreview.empty

        for event in events where event.end > now {
            for index in 0..<blocksPerDay {
                let blockStart = dayStart.addingTimeInterval(Double(index) * blockSeconds)
                let blockEnd = blockStart.addingTimeInterval(blockSeconds)
                let overlap = min(event.end, blockEnd).timeIntervalSince(max(event.start, blockStart))
                guard overlap > blockSeconds / 2 else { continue }
                // Past blocks, and blocks a session already claimed or plans
                // to, aren't the placeholder's to draw.
                guard blockEnd > now,
                      actual[index] == nil || actual[index] == sleepTypeId,
                      index >= projected.count || projected[index] == nil
                else { continue }
                // Where two events overlap, the one that says more about
                // where you'll be wins: being out beats a meeting, which
                // beats time held for something of your own.
                if let existing = preview.kinds[index],
                   placeholderRank(existing) >= placeholderRank(event.kind) { continue }
                preview.kinds[index] = event.kind
            }
        }

        // Badge the head of every surviving run, so a fragment left either side
        // of a session still reads as a meeting.
        for index in 0..<blocksPerDay where preview.kinds[index] != nil {
            if index == 0 || preview.kinds[index - 1] == nil {
                preview.iconBlocks.insert(index)
            }
        }
        return preview
    }

    private static func placeholderRank(_ kind: CalendarEventKind) -> Int {
        switch kind {
        case .appointment, .travel: 3
        case .meeting: 2
        case .workout, .meal: 1
        case .focusHold, .ignored: 0
        }
    }

    /// Blocks the active session still plans to cover (now → its target end),
    /// drawn dimmed as a preview. Excludes blocks already actually filled, so a
    /// block flips from projected to solid once the majority of it has elapsed.
    /// Ending early drops the session (and its projection); extending pushes
    /// `end` later, adding more projected blocks.
    static func projectedBlocks(
        for day: Date,
        session: (typeId: String, end: Date),
        actual: [String?],
        now: Date = Date()
    ) -> [String?] {
        let dayStart = Calendar.current.startOfDay(for: day)
        var blocks = [String?](repeating: nil, count: blocksPerDay)
        guard session.end > now else { return blocks }
        for index in 0..<blocksPerDay where actual[index] == nil {
            let blockStart = dayStart.addingTimeInterval(Double(index) * blockSeconds)
            let blockEnd = blockStart.addingTimeInterval(blockSeconds)
            let overlap = min(session.end, blockEnd).timeIntervalSince(max(now, blockStart))
            if overlap > blockSeconds / 2 {
                blocks[index] = session.typeId
            }
        }
        return blocks
    }
}

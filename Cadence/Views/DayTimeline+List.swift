import SwiftUI

/// The Day page's list drawn as a calendar: each session a block whose height
/// says how long it ran, so a two-hour stretch of focus and a five-minute
/// break no longer read as the same one line.
///
/// Height grows with the square root of a session's minutes rather than with
/// the minutes themselves. Drawn to scale, a five-minute break would be a
/// sliver too thin to name and a whole day several screens tall; on the root
/// a break still gets a full line, an hour gets three or so, and the order of
/// sizes is kept. The grid beside the list is the to-scale picture of the day;
/// the list is the one to read.
///
/// Time with nothing in it doesn't take room in proportion either: a gap is
/// one short spacer that says how long it was — untracked behind the clock,
/// free ahead of it.
enum DayTimelineLayout {
    /// A session this short is one line — its name and length. Anything
    /// longer gets a second line for when it ran.
    static let oneLineMaxMinutes: Double = 10
    /// The one-line block.
    static let minBlockHeight: CGFloat = 30
    /// The shortest two-line block — and every moment's, whose time is the
    /// point of it.
    static let twoLineHeight: CGFloat = 48
    /// Points per root-minute past that. 30m → ~52, 1h → ~74, 2h → ~104.
    static let heightPerRootMinute: CGFloat = 9.5
    /// A gap's spacer, whatever its length.
    static let gapHeight: CGFloat = 20
    /// The line marking the clock, on today with nothing running.
    static let nowHeight: CGFloat = 14
    /// Between neighbouring rows, so two blocks back to back still read as two.
    static let rowSpacing: CGFloat = 3
    /// Gaps shorter than this aren't worth a spacer: the row spacing says it.
    static let minGapMinutes: Double = 5

    /// Whether a session this long says when it ran, on a line of its own.
    static func showsTime(minutes: Double) -> Bool {
        minutes > oneLineMaxMinutes
    }

    static func blockHeight(minutes: Double) -> CGFloat {
        guard showsTime(minutes: minutes) else { return minBlockHeight }
        return max(twoLineHeight, heightPerRootMinute * CGFloat(minutes).squareRoot())
    }

    /// When an item starts and ends on the page. A wakeup, a bedtime or a
    /// note is a moment: it starts and ends at once. The running session runs
    /// to its target, or to now once it's past it.
    static func span(of item: DayListItem, now: Date) -> (start: Date, end: Date) {
        switch item {
        case .wakeup(let date), .bedtime(let date):
            return (date, date)
        case .entry(let entry):
            return entry.isNote ? (entry.startDate, entry.startDate) : (entry.startDate, entry.endDate)
        case .planned(let block):
            return (block.start, block.end)
        case .active(let session):
            return (session.startDate, max(session.targetEndDate, now))
        }
    }

    /// The rows the list draws: the items in order, a spacer wherever the day
    /// went quiet for a while, and — on today with nothing running — a line at
    /// the clock. A gap the clock falls inside is split there, so the part
    /// behind it reads as untracked and the part ahead as free.
    ///
    /// `now` is nil for any day but today: there's no clock to mark, and every
    /// gap is behind it.
    static func rows(items: [DayListItem], now: Date?) -> [DayTimelineRow] {
        let clock = now ?? .distantFuture
        var rows: [DayTimelineRow] = []
        var cursor: Date?

        func addGap(from start: Date, to end: Date) {
            guard end.timeIntervalSince(start) / 60 >= minGapMinutes else { return }
            rows.append(DayTimelineRow(kind: .gap(isFuture: start >= clock), start: start, end: end))
        }

        for item in items {
            let span = span(of: item, now: now ?? Date())
            if let from = cursor, span.start > from {
                if from < clock, clock < span.start {
                    addGap(from: from, to: clock)
                    addGap(from: clock, to: span.start)
                } else {
                    addGap(from: from, to: span.start)
                }
            }
            rows.append(DayTimelineRow(kind: .item(item), start: span.start, end: span.end))
            cursor = max(cursor ?? span.end, span.end)
        }

        // The clock, between what's happened and what's still to come. A
        // running session already says where now is, so it gets no line.
        guard let now, !items.contains(where: { if case .active = $0 { true } else { false } }),
              let first = rows.first, first.start <= now else { return rows }
        if let last = cursor, last < now {
            addGap(from: last, to: now)
        }
        let index = rows.firstIndex { $0.start >= now && !($0.isGap && $0.end <= now) } ?? rows.count
        rows.insert(DayTimelineRow(kind: .now, start: now, end: now), at: index)
        return rows
    }

    static func height(of row: DayTimelineRow) -> CGFloat {
        switch row.kind {
        case .gap: gapHeight
        case .now: nowHeight
        case .item:
            row.start == row.end ? twoLineHeight : blockHeight(minutes: row.minutes)
        }
    }

    /// The band the grid draws beside its clock: how much of the day the list
    /// is showing — but only while some of it is scrolled out of view. With
    /// every row on screen the band would only repeat the whole list, so
    /// there's none.
    static func band(frames: [DayRowFrame], viewportHeight: CGFloat) -> ClosedRange<Double>? {
        let allInView = frames.allSatisfy { $0.minY >= -0.5 && $0.maxY <= viewportHeight + 0.5 }
        guard !allInView else { return nil }
        return visibleMinutes(frames: frames, viewportHeight: viewportHeight)
    }

    /// How much of the day the list is showing: the minutes from midnight at
    /// the viewport's top and bottom edges, read off the rows that cross them
    /// in proportion. Nil when no row is in view.
    static func visibleMinutes(frames: [DayRowFrame], viewportHeight: CGFloat) -> ClosedRange<Double>? {
        let shown = frames
            .filter { $0.maxY > 0 && $0.minY < viewportHeight }
            .sorted { $0.minY < $1.minY }
        guard let top = shown.first, let bottom = shown.last else { return nil }

        func minute(in frame: DayRowFrame, atY y: CGFloat) -> Double {
            let height = frame.maxY - frame.minY
            guard height > 0 else { return frame.startMinute }
            let fraction = Double(min(1, max(0, (y - frame.minY) / height)))
            return frame.startMinute + fraction * (frame.endMinute - frame.startMinute)
        }

        let start = minute(in: top, atY: 0)
        let end = minute(in: bottom, atY: viewportHeight)
        return min(start, end)...max(start, end)
    }
}

/// One row of the timeline list.
struct DayTimelineRow: Identifiable {
    enum Kind {
        case item(DayListItem)
        /// Time with nothing in it — ahead of the clock it's free.
        case gap(isFuture: Bool)
        /// The clock.
        case now
    }

    let kind: Kind
    let start: Date
    let end: Date

    var minutes: Double { end.timeIntervalSince(start) / 60 }

    var isGap: Bool {
        if case .gap = kind { return true }
        return false
    }

    var id: String {
        switch kind {
        case .item(let item): item.id
        case .gap: "gap-\(start.timeIntervalSinceReferenceDate)"
        case .now: "now"
        }
    }
}

/// Where one row sat in the list's scroll view, and the stretch of the day it
/// stands for — what the grid needs to mark how much of the day is in view.
struct DayRowFrame: Equatable {
    let minY: CGFloat
    let maxY: CGFloat
    let startMinute: Double
    let endMinute: Double
}

struct DayRowFramesKey: PreferenceKey {
    static var defaultValue: [DayRowFrame] = []
    static func reduce(value: inout [DayRowFrame], nextValue: () -> [DayRowFrame]) {
        value.append(contentsOf: nextValue())
    }
}

/// The coordinate space the list's rows measure themselves in: the scroll
/// view's own, so a row's position is where it sits in the viewport.
enum DayListSpace {
    static let name = "dayList"
}

extension View {
    /// Reports this row's place in the list, and the minutes from midnight it
    /// covers, for the grid's band.
    func reportsDaySpan(startMinute: Double, endMinute: Double) -> some View {
        background(
            GeometryReader { geo in
                let frame = geo.frame(in: .named(DayListSpace.name))
                Color.clear.preference(
                    key: DayRowFramesKey.self,
                    value: [DayRowFrame(minY: frame.minY, maxY: frame.maxY,
                                        startMinute: startMinute, endMinute: endMinute)]
                )
            }
        )
    }
}

/// How a block is drawn: done, under way, or still to come.
enum DayBlockStyle: Equatable {
    case done
    /// The running session, filled down to how far through it is.
    case active(progress: Double)
    /// Planned and not yet started: drawn as it will be once done, faded.
    case planned
}

/// One row of the timeline as a block: a wash of its colour, its icon and
/// name with its length at the right, and under the name when it ran. A
/// short session leaves the time off and is the one line.
struct DayBlock: View {
    let icon: String
    let name: String
    let color: Color
    /// At the right of the name — a session's length, a night's sleep. Nil
    /// for a moment that has none.
    let trailing: String?
    /// Under the name. Nil on a short session.
    let time: String?
    let height: CGFloat
    var style: DayBlockStyle = .done
    /// Whether something was written on it, shown as a mark by the name.
    var hasNote: Bool = false
    /// False for a note written on its own, which stands on the page bare.
    var filled: Bool = true

    private static let corner: CGFloat = 6

    var body: some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height,
                   alignment: time == nil ? .leading : .topLeading)
            .background(background)
            .opacity(style == .planned ? 0.45 : 1)
            .contentShape(RoundedRectangle(cornerRadius: Self.corner))
    }

    /// The icon's column and the air after it: what the time is indented
    /// by, so it lines up under the name.
    private static let iconColumn: CGFloat = 16 + 8

    private var content: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                TypeIcon(symbol: icon, size: 14)
                    .foregroundStyle(color)
                    .frame(width: 16)
                Text(name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(color)
                    .lineLimit(1)
                if hasNote {
                    Image(systemName: "text.bubble")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityLabel("Has a note")
                }
                Spacer(minLength: 8)
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            if let time {
                Text(time)
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary.opacity(0.8))
                    .lineLimit(1)
                    .padding(.leading, Self.iconColumn)
            }
        }
    }

    @ViewBuilder
    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: Self.corner)
        switch style {
        case .done, .planned:
            shape.fill(filled ? color.opacity(0.16) : .clear)
        case .active(let progress):
            shape.fill(color.opacity(0.10))
                .overlay(alignment: .top) {
                    // How far through it is, filling down the block.
                    Rectangle()
                        .fill(color.opacity(0.18))
                        .frame(height: height * min(1, max(0, progress)))
                        .frame(maxHeight: .infinity, alignment: .top)
                }
                .clipShape(shape)
                .overlay(shape.stroke(color.opacity(0.7), lineWidth: 1))
        }
    }
}

extension DayBlock {
    /// A session's block: its length at the right and, past ten minutes,
    /// when it ran under the name.
    init(icon: String, name: String, color: Color, row: DayTimelineRow,
         from start: Date, to end: Date, style: DayBlockStyle = .done, hasNote: Bool = false) {
        self.init(icon: icon, name: name, color: color,
                  trailing: TimeFormatting.durationLabel(minutes: Int(row.minutes.rounded())),
                  time: DayTimelineLayout.showsTime(minutes: row.minutes)
                      ? TimeFormatting.compactRange(from: start, to: end) : nil,
                  height: DayTimelineLayout.height(of: row), style: style, hasNote: hasNote)
    }

    /// A block from the day's plan, in its session type's icon and colour —
    /// or, for time away or an event with no type, the calendar's.
    init(planned block: PlannedBlock, name: String, row: DayTimelineRow,
         types: SessionTypeStore, style: DayBlockStyle) {
        let config = block.typeId.flatMap { types.displayConfig(for: $0) }
        let isAway = block.eventKind?.isAway ?? false
        self.init(icon: config?.icon ?? (isAway ? "mappin.and.ellipse" : "calendar"),
                  name: name, color: config?.color ?? Theme.textSecondary, row: row,
                  from: block.start, to: block.end, style: style)
    }
}

/// Time with nothing in it: a short spacer saying how long, lined up with
/// the blocks' names. Ahead of the clock it's time still free.
struct DayGapRow: View {
    let row: DayTimelineRow
    let isFuture: Bool

    var body: some View {
        let length = TimeFormatting.durationLabel(minutes: Int(row.minutes.rounded()))
        HStack(spacing: 8) {
            Text(isFuture ? "\(length) free" : length)
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(isFuture ? Theme.textSecondary : Theme.textTertiary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.leading, 10 + 16 + 8)
        .accessibilityLabel(isFuture ? "\(length) free" : "\(length) with nothing logged")
    }
}

/// The clock, between what's happened and what's planned.
struct DayNowLine: View {
    let now: Date

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(Theme.accent).frame(width: 6, height: 6)
            Rectangle().fill(Theme.accent).frame(height: 1)
            Text(TimeFormatting.compactClock(of: now))
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.accent)
                .fixedSize()
        }
        .accessibilityLabel("Now")
    }
}

/// One thing written on a day, for the Day page's Notes tab: what it was
/// written on, and the words.
struct DayNote: Identifiable {
    enum Source {
        /// The morning's sleep entry — what was said about the night.
        case sleep
        /// A session's reflection, or a note written on its own.
        case entry(SessionEntry)
    }

    let source: Source
    let text: String
    /// When it sits in the day: the wakeup for the night's, the session's
    /// start for one written on a session. Nil for a night with no wake time.
    let date: Date?

    var id: String {
        switch source {
        case .sleep: "sleep"
        case .entry(let entry): entry.id.uuidString
        }
    }

    /// The day's notes in the order they sit in it, the night's first.
    /// Anything with nothing written on it is left out.
    static func notes(entries: [SessionEntry], sleepNotes: String?, wake: Date?) -> [DayNote] {
        var notes = DaySummary.chronological(entries).compactMap { entry -> DayNote? in
            let text = entry.reflection?.trimmedNotes ?? ""
            return text.isEmpty ? nil : DayNote(source: .entry(entry), text: text, date: entry.startDate)
        }
        let night = sleepNotes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !night.isEmpty {
            notes.insert(DayNote(source: .sleep, text: night, date: wake), at: 0)
        }
        return notes
    }
}

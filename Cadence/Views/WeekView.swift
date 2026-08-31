import SwiftUI

/// One block per day: the day's sessions (as a 24-hour timeline or a stacked
/// averages bar) on the first line, sleep and habits on the second, and the
/// day's session list under both when the day is open.
struct WeekView: View {
    @Bindable var state: AppState

    var body: some View {
        let rows = DayRows.rows(from: earliestDataDate)

        GeometryReader { geo in
            // Row height matches the Day grid's rendered cell so all pages
            // show consistent row heights for a given window size.
            let barHeight = DayGridLayout.matchingCell(pageWidth: geo.size.width)
            ScrollViewReader { proxy in
                ScrollView {
                    WeekList(state: state, rows: rows, barHeight: barHeight)
                        .padding(.top, 16)
                        .padding(.bottom, 16)
                }
                .onAppear {
                    // Wait one layout turn so the target includes its
                    // optional session-summary rows before aligning it.
                    DispatchQueue.main.async {
                        if let today = rows.last(where: \.isToday) {
                            proxy.scrollTo(today.key, anchor: .bottom)
                        }
                    }
                }
            }
            .frame(width: geo.size.width, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var earliestDataDate: Date? {
        let earliestSession = state.statsStore.allDays
            .filter { !$0.sessionLog.isEmpty }
            .compactMap { DayRows.date(for: $0.date) }
            .min()
        return [earliestSession, state.sleepStore.earliestDate].compactMap(\.self).min()
    }
}

/// Column geometry shared by the Summary header and rows.
enum SummaryLayout {
    static let labelWidth: CGFloat = 64
    /// Wider than `labelWidth`: the session rows carry a start–end range
    /// rather than a single time, so they get their own column rather than
    /// squeezing every other page's labels to fit theirs. Sized for the
    /// longest range there is — one crossing noon, which has to spell out
    /// both suffixes ("11:30am-12:30pm") — so no row shrinks against its
    /// neighbours.
    static let sessionTimeColumnWidth: CGFloat = 122
    /// Looser than the grid pages: these rows are bars, not cells, so they
    /// need more breathing room to read as separate days.
    static let rowGap: CGFloat = 12
    /// The open/close chevron's column. Days with nothing to list still
    /// reserve it, so every bar on the page starts and ends in line.
    static let chevronWidth: CGFloat = 24
    /// Between a day's two bar rows — tighter than `rowGap`, so the pair
    /// reads as one day rather than as two.
    static let stackGap: CGFloat = 8
}

/// The Week rows themselves — kept ScrollView-free so snapshots can render it.
struct WeekList: View {
    let state: AppState
    let rows: [DayRow]
    var barHeight: CGFloat = 26

    private let labelWidth = SummaryLayout.labelWidth

    var body: some View {
        let statsByDay = Dictionary(uniqueKeysWithValues: state.statsStore.allDays.map { ($0.date, $0) })
        VStack(spacing: SummaryLayout.rowGap) {
            ForEach(rows) { row in
                if row.isFirstOfMonth {
                    MonthDivider(label: row.monthLabel, labelColumnWidth: labelWidth)
                        .padding(.horizontal, 20)
                }
                dayGroup(row, stats: statsByDay[row.key])
                    .id(row.key)
            }
        }
    }

    /// A day: its sessions bar, sleep and habits beneath it, and the day's
    /// session list under both while the day is open. The divider closes the
    /// group, so a day and its sessions never read as belonging to the day
    /// below.
    private func dayGroup(_ row: DayRow, stats: DailyStats?) -> some View {
        let entries = stats?.sessionLog ?? []
        // A day with nothing logged has nothing to open.
        let isExpanded = !entries.isEmpty && state.isSummaryDayExpanded(row.key)
        return VStack(alignment: .leading, spacing: SummaryLayout.rowGap) {
            VStack(alignment: .leading, spacing: SummaryLayout.stackGap) {
                sessionsRow(row, stats: stats, canExpand: !entries.isEmpty, isExpanded: isExpanded)
                if state.weekShowSleep || state.weekShowHabits {
                    metricsRow(row)
                }
            }
            if isExpanded {
                SessionSummaryList(
                    entries: entries,
                    typeStore: state.sessionTypeStore,
                    onSelect: { state.editReflection(for: $0) }
                )
                .padding(.horizontal, 20)
            }
            Rectangle()
                .fill(Theme.divider)
                .frame(height: 1)
        }
    }

    /// The day's headline: which day it is, what it was spent on, and the
    /// control that opens it. The whole row is the target as well as the
    /// chevron — the chevron is small, and the row is what you are pointing
    /// at when you want to see the day.
    private func sessionsRow(_ row: DayRow, stats: DailyStats?, canExpand: Bool, isExpanded: Bool) -> some View {
        HStack(spacing: 12) {
            DayRowLabel(dayNumber: row.dayNumber, weekdayLetter: row.weekdayLetter, isToday: row.isToday)
                .frame(width: labelWidth, alignment: .leading)

            if state.weekTimelineMode {
                timelineBar(row, stats: stats)
            } else {
                TypeBar(
                    segments: BarSegments.forDay(
                        stats: stats,
                        types: state.sessionTypeStore.orderedTypes,
                        activeSession: row.isToday ? state.activeSession : nil,
                        // With the sleep bar below, sleep is already shown —
                        // don't double-count it in the averages bar.
                        sleepMinutes: state.weekShowSleep ? 0 : state.sleepStore.minutes(forDayKey: row.key)
                    ),
                    height: barHeight,
                    cornerRadius: Theme.radius
                )
            }

            chevron(canExpand: canExpand, isExpanded: isExpanded, dayKey: row.key)
        }
        .padding(.horizontal, 20)
        .contentShape(Rectangle())
        .onTapGesture {
            guard canExpand else { return }
            state.toggleSummaryDay(row.key)
        }
        .help(canExpand ? (isExpanded ? "Hide this day's sessions" : "Show this day's sessions") : "")
    }

    /// Sleep and habits share the second line. Each says its own name now
    /// that the page carries no column titles.
    private func metricsRow(_ row: DayRow) -> some View {
        HStack(spacing: 12) {
            if state.weekShowSleep {
                metricLabel("Sleep")
                    .frame(width: labelWidth, alignment: .leading)
                SleepDurationBar(
                    minutes: state.sleepStore.nightDuration(forDayKey: row.key),
                    height: barHeight
                )
            } else {
                // Holds the label column so the habits bar stays in line with
                // the sessions bar above it.
                Color.clear.frame(width: labelWidth, height: 1)
            }

            if state.weekShowHabits {
                metricLabel("Habits")
                    .fixedSize()
                HabitProgressBar(store: state.habitStore, dateKey: row.key, height: barHeight)
            }

            // Clears the chevron's column above.
            Color.clear.frame(width: SummaryLayout.chevronWidth, height: 1)
        }
        .padding(.horizontal, 20)
    }

    private func metricLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 15))
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
    }

    @ViewBuilder
    private func chevron(canExpand: Bool, isExpanded: Bool, dayKey: String) -> some View {
        if canExpand {
            IconButton(symbol: isExpanded ? "chevron.up" : "chevron.down",
                       size: 13, box: SummaryLayout.chevronWidth) {
                state.toggleSummaryDay(dayKey)
            }
        } else {
            Color.clear.frame(width: SummaryLayout.chevronWidth, height: 1)
        }
    }

    private func timelineBar(_ row: DayRow, stats: DailyStats?) -> some View {
        // No sleepIntervals: the sleep column already covers sleep, so the
        // timeline leaves those stretches as the empty track color.
        let blocks = DayTimeline.blockTypes(
            for: row.date,
            log: stats?.sessionLog ?? [],
            activeSession: row.isToday ? state.activeSession.map { ($0.typeId, $0.startDate) } : nil
        )
        // Today's active session projects its remaining time, dimmed —
        // matching the Day grid.
        let projected: [String?]? = (row.isToday ? state.activeSession : nil).map { session in
            DayTimeline.projectedBlocks(
                for: row.date,
                session: (session.typeId, session.targetEndDate),
                actual: blocks
            )
        }
        let window = DayTimeline.weekTimelineBlocks
        return DayTimelineBar(
            actual: Array(blocks[window]),
            projected: projected.map { Array($0[window]) },
            height: barHeight
        ) { typeId in
            state.sessionTypeStore.displayConfig(for: typeId)?.color ?? Theme.cellEmpty
        }
    }
}

/// A single fixed-clock-window bar: every session run drawn at its clock
/// position, so times align vertically across the Summary rows.
struct DayTimelineBar: View {
    let actual: [String?]
    var projected: [String?]? = nil
    let height: CGFloat
    let color: (String) -> Color

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let blockWidth = width / CGFloat(max(1, actual.count))
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Theme.cellEmpty)
                ForEach(Array(DayTimeline.segments(from: actual).enumerated()), id: \.offset) { _, segment in
                    segmentShape(segment, blockWidth: blockWidth)
                        .fill(color(segment.typeId))
                }
                if let projected {
                    ForEach(Array(DayTimeline.segments(from: projected).enumerated()), id: \.offset) { _, segment in
                        segmentShape(segment, blockWidth: blockWidth)
                            .fill(color(segment.typeId).opacity(0.5))
                    }
                }
            }
            // Events butt up against each other as plain rectangles; only the
            // bar as a whole gets rounded corners.
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .frame(height: height)
    }

    private func segmentShape(_ segment: DayTimeline.TimelineSegment, blockWidth: CGFloat) -> some Shape {
        let x = CGFloat(segment.start) * blockWidth
        let width = max(2, CGFloat(segment.length) * blockWidth)
        return Rectangle()
            .path(in: CGRect(x: x, y: 0, width: width, height: height))
    }
}

/// The Week view's sleep column: last night's full duration on a fixed
/// 5-to-10-hour scale so bar lengths compare across days, colored by how
/// close the night landed to the 8-9h target.
struct SleepDurationBar: View {
    let minutes: Int?
    let height: CGFloat

    /// The scale is zoomed to the range worth telling apart — a 5h night is
    /// an empty bar and 10h+ fills it.
    private static let scaleStartHours = 5.0
    private static let scaleEndHours = 10.0

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(Theme.cellEmpty)
                if let hours, hours > 0 {
                    RoundedRectangle(cornerRadius: Theme.radius)
                        .fill(Self.color(forHours: hours))
                        .frame(width: max(4, Self.fillFraction(hours: hours) * geo.size.width))
                }
                if let label {
                    BarLabel(text: Text(label))
                }
            }
        }
        .frame(height: height)
        .help(minutes.map { "\($0 / 60)h \(String(format: "%02d", $0 % 60))m of sleep" } ?? "No sleep entry")
    }

    private var hours: Double? {
        minutes.map { Double($0) / 60 }
    }

    /// How far along the 5-10h scale a night sits, clamped to the ends.
    static func fillFraction(hours: Double) -> Double {
        let span = scaleEndHours - scaleStartHours
        return min(1, max(0, (hours - scaleStartHours) / span))
    }

    /// 8-9h is on target; the shoulders either side are a warning; past 10h
    /// or under 6.5h is off target.
    static func color(forHours hours: Double) -> Color {
        if hours >= 8, hours <= 9 { return Theme.statusGood }
        if hours >= 6.5, hours <= 10 { return Theme.statusWarn }
        return Theme.statusBad
    }

    /// "9h" / "9.5h" — hours slept, shown inside the bar.
    private var label: String? {
        guard let minutes, minutes > 0 else { return nil }
        let hours = Double(minutes) / 60
        return hours == hours.rounded() ? "\(Int(hours))h" : String(format: "%.1fh", hours)
    }
}

/// The small count/duration label drawn inside a Summary bar.
struct BarLabel: View {
    let text: Text

    var body: some View {
        text
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.leading, 5)
    }
}

/// The Week view's habits column: a progress bar of that day's completed
/// habits out of the total.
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
                if total > 0 {
                    BarLabel(text: Text("\(done)")
                        + Text(" / \(total)").foregroundStyle(Theme.textPrimary.opacity(0.5)))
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

import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Shared geometry for the Day page's two columns: the 24-hour grid on the
/// left, the day's list on the right.
enum DayLayout {
    /// The list stops growing here. The timeline column stays where it is on
    /// the left however wide the window gets; the list takes the whole rest of
    /// the page and centres its rows inside it at this width, so a wide window
    /// gives the day room without stretching a line of it across the screen.
    static let maxListWidth: CGFloat = 640
    /// One grid cell — a slice of an hour — and the air around it. One gap
    /// for both axes, so the grid reads as an even field rather than as rows
    /// that happen to sit near each other.
    static let cellWidth: CGFloat = 8
    static let cellGap: CGFloat = 4
    /// The hour rows grow into a tall window and shrink to fit a short one.
    /// All 24 always fit: the column doesn't scroll, so a row that didn't fit
    /// would simply be missing. Past the ceiling they stop growing — eight
    /// points wide, a cell much taller than this stops reading as a cell.
    static let minCellHeight: CGFloat = 9
    static let maxCellHeight: CGFloat = 22
    /// The hour's numeral or dot, and the air before its cells.
    static let labelWidth: CGFloat = 22
    static let labelGap: CGFloat = 12
    /// The gutter each column keeps at both its edges.
    static let gutter: CGFloat = 20
    /// Cells per hour row: five-minute slices where there's room for twelve,
    /// quarter hours where there isn't.
    static let fineCells = 12
    static let coarseCells = 4
    /// What the list column needs left over before the grid may take the
    /// finer grain — under this the list is doing the reading, not the grid.
    static let minListWidth: CGFloat = 320
    /// Between the icon and the text it leads, on every list row.
    static let iconWidth: CGFloat = 16
    static let iconGap: CGFloat = 10
    /// Between list rows, and between the two lines inside one.
    static let listRowGap: CGFloat = 11
    static let detailGap: CGFloat = 4
    /// A habit's checkbox and streak chip: square at one digit, and only as
    /// wide as the longest streak in the list needs past that.
    static let habitBoxSize: CGFloat = 26
    static let streakDigitWidth: CGFloat = 9
    static let streakChipPad: CGFloat = 12

    /// The width every streak chip takes, so the boxes beside them line up
    /// however long the figures are.
    static func streakWidth(streaks: [Int]) -> CGFloat {
        let digits = streaks.map { "\($0)".count }.max() ?? 1
        return max(habitBoxSize, CGFloat(digits) * streakDigitWidth + streakChipPad)
    }

    /// How wide the list's rows draw on a page of this width: the rest of the
    /// page once the timeline column has taken its share, up to the cap.
    static func listWidth(pageWidth: CGFloat, cells: Int) -> CGFloat {
        min(maxListWidth, max(0, pageWidth - timelineColumnWidth(cells: cells)))
    }

    /// The cell height that fits all 24 hours into the page, grown to fill it
    /// up to the ceiling.
    static func cellHeight(viewportHeight: CGFloat) -> CGFloat {
        let forRows = viewportHeight - 2 * gutter - 23 * cellGap
        return min(maxCellHeight, max(minCellHeight, forRows / 24))
    }

    static func gridWidth(cells: Int) -> CGFloat {
        CGFloat(cells) * cellWidth + CGFloat(cells - 1) * cellGap
    }

    /// The whole left column: its gutters, the hour labels, and the cells.
    static func timelineColumnWidth(cells: Int) -> CGFloat {
        2 * gutter + labelWidth + labelGap + gridWidth(cells: cells)
    }

    /// Room before the grid that centres the grid and the list together on
    /// a page wider than the two of them need; none on a narrower one.
    static func leadingInset(pageWidth: CGFloat, cells: Int) -> CGFloat {
        max(0, (pageWidth - timelineColumnWidth(cells: cells) - maxListWidth - gutter) / 2)
    }

    /// The finer grain only while the list still has room to read.
    static func cells(pageWidth: CGFloat) -> Int {
        pageWidth - timelineColumnWidth(cells: fineCells) >= minListWidth
            ? fineCells : coarseCells
    }
}

/// The Day page: one day at a time — the day's 24 hours down the left, and
/// everything it holds down the right. The header at the top says which day
/// it is, and its calendar picks another.
struct DayView: View {
    @Bindable var state: AppState
    /// Off on the phone, whose navigation bar carries the day and its
    /// buttons instead.
    var showsStrip = true

    var body: some View {
        VStack(spacing: 0) {
            if showsStrip {
                DayStrip(state: state)
            }

            PeriodPage { size in
                // Periodic so the grid's running session and its meetings
                // creep forward without any interaction.
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    DayColumns(state: state, day: state.selectedDay,
                               pageWidth: size.width, viewportHeight: size.height,
                               now: context.date)
                        .historyLock(state.isHistoryLocked(from: state.selectedDay, now: context.date),
                                     state: state)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The day's two columns: the whole day's grid on the left, always in view,
/// and the day's list on the right — its sessions, habits, notes and night,
/// each under its own heading — which scrolls under it when there's more
/// than a page of it.
struct DayColumns: View {
    let state: AppState
    let day: Date
    let pageWidth: CGFloat
    /// The page's height: what the grid sizes its rows to fit.
    var viewportHeight: CGFloat = 900
    var now: Date = Date()
    /// Snapshots render nothing inside a ScrollView, so they turn it off and
    /// take the list at its full height.
    var scrolls: Bool = true
    /// The stretch of the day the list has in view, in minutes from midnight,
    /// which the grid marks beside its clock.
    @State private var visibleMinutes: ClosedRange<Double>?

    var body: some View {
        let cells = DayLayout.cells(pageWidth: pageWidth)
        let columnWidth = DayLayout.timelineColumnWidth(cells: cells)
        let dayKey = DayRows.key(for: day)
        // Today's log lives on `today` and is only folded into `allDays` when
        // it saves, so read it from there rather than from the history.
        let stats = state.stats(forDayKey: dayKey)
        let isToday = day == Calendar.current.startOfDay(for: now)

        // Capped, the rows keeping their width on a wide window instead of
        // stretching, and the grid and the list centred on the page as one,
        // the grid right beside the list rather than off at the window's
        // left edge. The scroller still runs down the page's right edge.
        let inset = DayLayout.leadingInset(pageWidth: pageWidth, cells: cells)
        let list = DayEntryList(state: state, day: day, dayKey: dayKey, stats: stats,
                                planned: isToday ? state.upcomingPlan(now: now) : [],
                                active: isToday ? state.liveSession(now: now) : nil,
                                now: isToday ? now : nil)
            .frame(maxWidth: DayLayout.maxListWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        let scroller = Group {
            if scrolls {
                ScrollView { list }
            } else {
                list
            }
        }
        .coordinateSpace(name: DayListSpace.name)
        .onPreferenceChange(DayRowFramesKey.self) { frames in
            let shown = DayTimelineLayout.band(frames: frames, viewportHeight: viewportHeight)
            if shown != visibleMinutes { visibleMinutes = shown }
        }

        HStack(alignment: .top, spacing: 0) {
            DayHourGrid(
                cellColors: DaySummary.gridColors(state: state, day: day, stats: stats,
                                                  isToday: isToday, cellsPerHour: cells, now: now),
                cells: cells,
                cellHeight: DayLayout.cellHeight(viewportHeight: viewportHeight),
                nowCell: isToday
                    ? TimeFormatting.minutesFromMidnight(of: now) * cells / 60
                    : nil,
                visibleMinutes: visibleMinutes
            )
            .frame(width: columnWidth, alignment: .trailing)
            .padding(.leading, inset)

            scroller
        }
        .frame(height: viewportHeight, alignment: .top)
        .frame(maxWidth: .infinity)
    }
}

/// The day's 24 hours, one row an hour, midnight at the top: each row is the
/// hour cut into equal cells, filled with the colour of whatever covered it.
/// The clock reads down the left — midnight, noon and the sixes named, the
/// quarters between them a larger dot — so a row can be found without
/// counting.
struct DayHourGrid: View {
    /// One colour per cell, `cells` of them per hour, nil where the day has
    /// nothing to say.
    let cellColors: [Color?]
    let cells: Int
    /// How tall a row draws, which the page's height decides.
    let cellHeight: CGFloat
    /// The cell the clock is inside, when the day being shown is today.
    var nowCell: Int? = nil
    /// The stretch of the day the list beside it has in view, in minutes from
    /// midnight: its hours are brightened on the clock.
    var visibleMinutes: ClosedRange<Double>? = nil

    var body: some View {
        VStack(spacing: DayLayout.cellGap) {
            ForEach(0..<24, id: \.self) { hour in
                HStack(spacing: DayLayout.labelGap) {
                    // Held to the row's height: left to itself the label's
                    // line box is taller than a cell, and it was the label,
                    // not the gap, setting how far apart the rows sat.
                    hourLabel(hour)
                        .frame(width: DayLayout.labelWidth, height: cellHeight)
                    HStack(spacing: DayLayout.cellGap) {
                        ForEach(0..<cells, id: \.self) { index in
                            RoundedRectangle(cornerRadius: Theme.radius)
                                .fill(color(hour: hour, index: index))
                                .frame(width: DayLayout.cellWidth, height: cellHeight)
                                .nowRing(hour * cells + index == nowCell)
                        }
                    }
                }
            }
        }
        .padding(DayLayout.gutter)
    }

    /// Whether any of this hour is in view in the list.
    private func isShown(_ hour: Int) -> Bool {
        guard let shown = visibleMinutes else { return false }
        return Double(hour + 1) * 60 > shown.lowerBound && Double(hour) * 60 < shown.upperBound
    }

    private func color(hour: Int, index: Int) -> Color {
        let position = hour * cells + index
        guard position < cellColors.count else { return Theme.cellEmpty }
        return cellColors[position] ?? Theme.cellEmpty
    }

    /// Only midnight, noon and the sixes are written; three and nine are a
    /// larger dot, and the hours between them a small one. Four numerals down
    /// a column of dots read as a list of numbers — two read as a clock.
    @ViewBuilder
    private func hourLabel(_ hour: Int) -> some View {
        let clock = hour % 12 == 0 ? 12 : hour % 12
        let shown = isShown(hour)
        if clock == 12 || clock == 6 {
            Text("\(clock)")
                .font(.system(size: 15))
                .foregroundStyle(shown ? Theme.textPrimary : Theme.textSecondary)
                .lineLimit(1)
                .fixedSize()
        } else {
            let size: CGFloat = (clock == 3 || clock == 9) ? 4 : 2
            Circle()
                .fill(shown ? Theme.textSecondary : Theme.textTertiary)
                .frame(width: size, height: size)
        }
    }
}

/// Opening one of the day's rows to edit what it holds: a click on the Mac,
/// a press and hold on a phone. A tap is too cheap on a touch screen — the
/// rows sit under a finger that is also scrolling the list and swiping
/// between days, and a stray one opened a form over the page — so the phone
/// asks for a deliberate hold, answering with a tick of haptic when it takes.
private struct OpensEntry: ViewModifier {
    let help: String
    let action: () -> Void
    /// Lights the row while it is being held, so the wait reads as the row
    /// answering rather than as nothing happening.
    @State private var isPressing = false

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .contentShape(Rectangle())
            .background(
                Theme.chip
                    .opacity(isPressing ? 0.6 : 0)
                    // Wider than the words, so the light reads as the row
                    // being held rather than as its text being selected.
                    .padding(.horizontal, -8)
                    .padding(.vertical, -5)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
            )
            .onLongPressGesture(minimumDuration: Self.holdDuration) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                action()
            } onPressingChanged: { pressing in
                withAnimation(.easeOut(duration: 0.15)) { isPressing = pressing }
            }
        #else
        Button(action: action) { content }
            .buttonStyle(.plain)
            .help(help)
        #endif
    }

    /// Long enough that a tap made in passing doesn't open anything, short
    /// enough that a deliberate press isn't a wait.
    static let holdDuration: TimeInterval = 0.35
}

extension View {
    func opensEntry(_ help: String, action: @escaping () -> Void) -> some View {
        modifier(OpensEntry(help: help, action: action))
    }
}

/// The parts of the Day page's list, top to bottom, each under its own
/// heading with a rule between it and the next.
enum DaySection: String, CaseIterable, Identifiable {
    case planner = "Day planner"
    case sessions = "Sessions"
    case habits = "Habits"
    case notes = "Notes"
    case sleep = "Sleep"

    var id: String { rawValue }

    /// The sections the parts in use leave. The timeline stays whatever's
    /// off — it carries the wakeup and the calendar too — but is only called
    /// Sessions while there are sessions to call it after. The Day planner
    /// heads the list on today only, while sessions are on.
    static func available(_ preferences: PreferencesStore, isToday: Bool = false) -> [DaySection] {
        allCases.filter {
            switch $0 {
            case .planner: isToday && preferences.sessionsEnabled
            case .habits: preferences.habitsEnabled
            case .sleep: preferences.sleepEnabled
            default: true
            }
        }
    }

    func label(_ preferences: PreferencesStore) -> String {
        self == .sessions && !preferences.sessionsEnabled ? "Day" : rawValue
    }
}

/// The day's right column, every part of the day under its own heading: the
/// day as a timeline of blocks — what happened, what's under way, and what's
/// still planned; the habits, each with the streak it stands at and a box to
/// tick it off; everything written on the day, in the order it was; and the
/// night that began it.
struct DayEntryList: View {
    let state: AppState
    let day: Date
    let dayKey: String
    let stats: DailyStats?
    /// Today's plan still to come, drawn at half strength among the day's
    /// entries. Empty for any other day.
    var planned: [PlannedBlock] = []
    /// The session running now, highlighted where it falls. Nil for any
    /// other day.
    var active: Session?
    /// The clock, on today: where the timeline's past turns into its plan.
    /// Nil for any other day.
    var now: Date? = nil

    var body: some View {
        let sections = DaySection.available(state.preferences, isToday: now != nil)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(sections.enumerated()), id: \.element) { index, section in
                if index > 0 {
                    Rectangle()
                        .fill(Theme.divider)
                        .frame(height: 1)
                        .padding(.vertical, 24)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(section.label(state.preferences))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 8)
                    // A night not in yet: the way to add it, on its heading.
                    if section == .sleep, !isNightLogged {
                        Button("Add") { state.openSleepEntry(for: day) }
                            .buttonStyle(.plain)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.nightBright)
                            .help("Add this night")
                    }
                }
                .padding(.bottom, 12)
                switch section {
                case .planner: if let now { DayPlannerStatusRow(state: state, now: now) }
                case .sessions: sessionsList
                case .habits: DayHabitList(state: state, day: day)
                case .notes: notesList
                case .sleep: DayNightRow(state: state, day: day)
                }
            }
        }
        .padding(DayLayout.gutter)
    }

    /// The day as blocks. Notes written on their own are the Notes
    /// section's.
    @ViewBuilder
    private var sessionsList: some View {
        let sessions = (stats?.sessionLog ?? []).filter { !$0.isNote }
        let items = DaySummary.dayItems(entries: sessions, wake: wakeDate, bed: bedDate,
                                        planned: planned, active: active)
        if items.isEmpty {
            emptyText(state.preferences.sessionsEnabled ? "No sessions yet." : "Nothing yet.")
        } else {
            VStack(alignment: .leading, spacing: DayTimelineLayout.rowSpacing) {
                ForEach(DayTimelineLayout.rows(items: items, now: now)) { row in
                    timelineRow(row)
                        .frame(height: DayTimelineLayout.height(of: row))
                        .reportsDaySpan(startMinute: minute(of: row.start),
                                        endMinute: minute(of: row.end))
                }
            }
        }
    }

    /// Everything written on the day, in the order it was: what was said
    /// about the night, about each session, and notes written on their own.
    /// Each says what it was written on and when, and opens it to edit.
    @ViewBuilder
    private var notesList: some View {
        let notes = DayNote.notes(entries: stats?.sessionLog ?? [],
                                  sleepNotes: state.preferences.sleepEnabled
                                      ? state.sleepStore.entry(for: dayKey)?.notes : nil,
                                  wake: wakeDate)
        if notes.isEmpty {
            emptyText("Nothing added yet")
        } else {
            VStack(alignment: .leading, spacing: 22) {
                ForEach(notes) { note in
                    noteRow(note)
                }
            }
        }
    }

    private func emptyText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 15))
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func noteRow(_ note: DayNote) -> some View {
        NoteRow(state: state, note: note)
            .opensEntry(NoteRow.help(note)) { NoteRow.open(note, day: day, state: state) }
    }

    /// Minutes from this day's midnight — past 1440 for an evening that ran
    /// over into the next day, so the grid's band stops at its foot.
    private func minute(of date: Date) -> Double {
        date.timeIntervalSince(day) / 60
    }


    /// Whether the night that began the day has either end of it in.
    private var isNightLogged: Bool {
        SleepSummaryView.isLogged(state.sleepStore.entry(for: dayKey))
    }

    /// When this day's sleep entry says the day started, or nil before one
    /// has been written.
    private var wakeDate: Date? {
        guard state.preferences.sleepEnabled,
              let wakeMinutes = state.sleepStore.entry(for: dayKey)?.wakeMinutes else { return nil }
        return day.addingTimeInterval(Double(wakeMinutes) * 60)
    }

    /// When this day ended in sleep — credited back retroactively by the NEXT
    /// day's entry, so it appears once that morning is logged.
    private var bedDate: Date? {
        guard state.preferences.sleepEnabled,
              let retro = state.sleepStore.retroBedtime(forDayKey: dayKey) else { return nil }
        return day.addingTimeInterval(Double(retro.minutes) * 60)
    }

    // MARK: - Timeline

    @ViewBuilder
    private func timelineRow(_ row: DayTimelineRow) -> some View {
        switch row.kind {
        case .gap(let isFuture): DayGapRow(row: row, isFuture: isFuture)
        case .now: DayNowLine(now: row.start)
        case .item(let item):
            switch item {
            case .wakeup(let wake): wakeupRow(wake)
            case .bedtime(let bed): bedtimeRow(bed)
            case .planned(let block): plannedBlock(block, row: row)
            case .active(let session): activeBlock(session, row: row)
            case .entry(let entry): entryBlock(entry, row: row)
            }
        }
    }

    /// A session's length, and — past ten minutes — when it ran.
    private func block(icon: String, name: String, color: Color, row: DayTimelineRow,
                       from start: Date, to end: Date, style: DayBlockStyle,
                       hasNote: Bool = false) -> some View {
        DayBlock(icon: icon, name: name, color: color, row: row,
                 from: start, to: end, style: style, hasNote: hasNote)
    }

    /// A night's length, for the wakeup that ends it or the bedtime that
    /// starts it. Nil until both ends of it are logged.
    private func nightLength(dayKey: String) -> String? {
        state.sleepStore.nightDuration(forDayKey: dayKey).map(TimeFormatting.durationLabel)
    }

    private func entryBlock(_ entry: SessionEntry, row: DayTimelineRow) -> some View {
        let kind = DaySummary.kind(of: entry, types: state.sessionTypeStore)
        let hasNote = !(entry.reflection?.trimmedNotes ?? "").isEmpty
        return Group {
            if entry.isNote {
                DayBlock(icon: kind.icon, name: kind.name, color: kind.color, trailing: nil,
                         time: TimeFormatting.compactClock(of: entry.startDate),
                         height: DayTimelineLayout.height(of: row), hasNote: hasNote, filled: false)
            } else {
                block(icon: kind.icon, name: kind.name, color: kind.color, row: row,
                      from: entry.startDate, to: entry.endDate, style: .done, hasNote: hasNote)
            }
        }
        .opensEntry("Edit this entry") { state.editReflection(for: entry) }
    }

    /// A block still to come from today's plan: the block it will be once
    /// it's done, faded, so the rest of the day reads at a glance as how much
    /// it still holds without passing for any of it having happened.
    private func plannedBlock(_ block: PlannedBlock, row: DayTimelineRow) -> some View {
        let isAway = block.eventKind?.isAway ?? false
        return DayBlock(planned: block, name: isAway ? "\(block.title) · out" : block.title,
                        row: row, types: state.sessionTypeStore, style: .planned)
            .accessibilityLabel("Planned: \(block.title)")
    }

    /// The session running now: a block to its target length, filling down
    /// as it goes. Opening it opens the session — when it's this device's.
    /// On the phone it can be the Mac's, which says so and opens nothing:
    /// it's the Mac's to change.
    @ViewBuilder
    private func activeBlock(_ session: Session, row: DayTimelineRow) -> some View {
        if let config = state.sessionTypeStore.displayConfig(for: session.typeId) {
            let isHere = state.activeSession != nil
            let tile = block(icon: config.icon, name: isHere ? config.name : "\(config.name) · on Mac",
                              color: config.color, row: row, from: session.startDate, to: row.end,
                              style: .active(progress: (now ?? Date()).timeIntervalSince(session.startDate)
                                                 / max(1, row.end.timeIntervalSince(session.startDate))))
            if isHere {
                tile
                    .opensEntry("Open the running session") { state.activePanel = .activeSession }
                    .accessibilityLabel("Running now: \(config.name)")
            } else {
                tile.accessibilityLabel("Running on your Mac: \(config.name)")
            }
        }
    }

    /// The morning's wakeup, synthesized from the day's sleep entry, with the
    /// night it ended at the right. Opening it opens that entry, and what was
    /// written about the night.
    private func wakeupRow(_ wake: Date) -> some View {
        let notes = state.sleepStore.entry(for: dayKey)?
            .notes.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return DayBlock(icon: "sun.max", name: "Wakeup", color: Theme.nightBright,
                        trailing: nightLength(dayKey: dayKey),
                        time: TimeFormatting.compactClock(of: wake),
                        height: DayTimelineLayout.twoLineHeight, hasNote: !notes.isEmpty)
            .opensEntry("Edit this day's sleep") { state.openSleepEntry(for: day) }
    }

    /// The evening's bedtime, credited back by the following day's sleep
    /// entry, with the night it began at the right. Opening it opens the
    /// entry it came from — the next morning's.
    private func bedtimeRow(_ bed: Date) -> some View {
        let night = state.sleepStore.retroBedtime(forDayKey: dayKey)
            .flatMap { nightLength(dayKey: $0.entryDayKey) }
        return DayBlock(icon: "moon", name: "Sleep", color: Theme.nightBright, trailing: night,
                        time: TimeFormatting.compactClock(of: bed),
                        height: DayTimelineLayout.twoLineHeight)
            .opensEntry("Edit the night this bedtime began") {
                if let retro = state.sleepStore.retroBedtime(forDayKey: dayKey),
                   let nextDay = DayRows.date(for: retro.entryDayKey) {
                    state.openSleepEntry(for: nextDay)
                }
            }
    }
}

/// The reference cell size the Habit page matches its columns to, so its grid
/// reads consistently at any window size.
enum DayGridLayout {
    static let cellGap: CGFloat = 5
    static let groupGap: CGFloat = 15
    static let rowGap: CGFloat = 5
    static let labelWidth: CGFloat = 64
    static let labelGap: CGFloat = 14
    /// The cell size every page aims for. Row size is driven by width alone,
    /// so a shorter window scrolls instead of shrinking its rows.
    static let standardCell: CGFloat = 24

    /// The size a cell wants based on fitting 12 columns across `totalWidth`
    /// (the full view width, before the 20pt side padding).
    static func widthCell(totalWidth: CGFloat) -> CGFloat {
        (totalWidth - 40 - labelWidth - labelGap - 2 * groupGap - 9 * cellGap) / 12
    }

    /// The cell size for a page of this width: the standard size, shrunk only
    /// when the window is too narrow to fit 12 columns at it.
    static func cell(forWidth totalWidth: CGFloat) -> CGFloat {
        max(6, min(standardCell, widthCell(totalWidth: totalWidth)))
    }

    /// The reference cell size, for other pages to match their rows to.
    static func matchingCell(pageWidth: CGFloat) -> CGFloat {
        cell(forWidth: pageWidth)
    }
}

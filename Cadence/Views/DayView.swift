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

    /// The tabs over the list: their row, and the air above it.
    static let tabBarHeight: CGFloat = gutter + Theme.controlHeight
    /// The tabs across the top of a phone's page, straight under the header:
    /// their row and a little air either side of it.
    static let topTabBarHeight: CGFloat = Theme.controlHeight + 16

    static func gridWidth(cells: Int) -> CGFloat {
        CGFloat(cells) * cellWidth + CGFloat(cells - 1) * cellGap
    }

    /// The whole left column: its gutters, the hour labels, and the cells.
    static func timelineColumnWidth(cells: Int) -> CGFloat {
        2 * gutter + labelWidth + labelGap + gridWidth(cells: cells)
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
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    /// A phone hasn't the width for the tabs to sit over the list alone:
    /// they run across the page under the header instead.
    private var tabsOnTop: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    var body: some View {
        VStack(spacing: 0) {
            DayStrip(state: state)

            PeriodPage { size in
                // Periodic so the grid's running session and its meetings
                // creep forward without any interaction.
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    DayColumns(state: state, day: state.selectedDay,
                               pageWidth: size.width, viewportHeight: size.height,
                               now: context.date, tabsOnTop: tabsOnTop)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The day's two columns: the whole day's grid on the left, always in view,
/// and the day's list on the right, which scrolls under it when there's more
/// than a page of it. Nothing is drawn between them: the list's headings and
/// the air either side are enough to keep the two apart.
///
/// On a phone the tabs run across the top of the page instead, and only the
/// Sessions tab keeps the grid: it is the sessions drawn another way, and
/// beside habits or notes it only takes the width they need.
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
    /// The phone's layout: tabs across the top, the grid on Sessions only.
    var tabsOnTop: Bool = false
    /// The stretch of the day the list has in view, in minutes from midnight,
    /// which the grid marks beside its clock.
    @State private var visibleMinutes: ClosedRange<Double>?
    /// Which of the day's three lists is showing. Kept as you step between
    /// days, so reading back through a week's notes stays on the notes.
    @State private var tab: DayListTab = .sessions

    var body: some View {
        let showsGrid = !tabsOnTop || tab == .sessions
        let cells = DayLayout.cells(pageWidth: pageWidth)
        let columnWidth = DayLayout.timelineColumnWidth(cells: cells)
        let dayKey = DayRows.key(for: day)
        // Today's log lives on `today` and is only folded into `allDays` when
        // it saves, so read it from there rather than from the history.
        let stats = state.statsStore.today.date == dayKey
            ? state.statsStore.today
            : state.statsStore.allDays.first { $0.date == dayKey }
        let isToday = day == Calendar.current.startOfDay(for: now)
        let tabsHeight = tabsOnTop ? DayLayout.topTabBarHeight : DayLayout.tabBarHeight
        // What's left for the grid and the list under the tabs that sit
        // across the page; beside them, the grid has the page's full height.
        let bodyHeight = tabsOnTop ? viewportHeight - tabsHeight : viewportHeight

        // Capped, then centred in whatever the timeline column left: the
        // rows keep their width on a wide window instead of stretching,
        // and the scroller still runs down the page's right edge.
        let list = DayEntryList(state: state, day: day, dayKey: dayKey, stats: stats,
                                tab: tab,
                                planned: isToday ? state.upcomingPlan(now: now) : [],
                                active: isToday ? state.activeSession : nil,
                                now: isToday ? now : nil)
            .frame(maxWidth: DayLayout.maxListWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        let scroller = Group {
            if scrolls {
                ScrollView { list }
            } else {
                list
            }
        }
        .coordinateSpace(name: DayListSpace.name)
        .onPreferenceChange(DayRowFramesKey.self) { frames in
            let shown = DayTimelineLayout.band(
                frames: frames,
                viewportHeight: tabsOnTop ? bodyHeight : viewportHeight - DayLayout.tabBarHeight)
            if shown != visibleMinutes { visibleMinutes = shown }
        }

        VStack(spacing: 0) {
            if tabsOnTop {
                DayListTabs(selection: $tab)
                    .padding(.horizontal, DayLayout.gutter)
                    .frame(height: tabsHeight)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(alignment: .top, spacing: 0) {
                if showsGrid {
                    DayHourGrid(
                        cellColors: DaySummary.gridColors(state: state, day: day, stats: stats,
                                                          isToday: isToday, cellsPerHour: cells, now: now),
                        cells: cells,
                        cellHeight: DayLayout.cellHeight(viewportHeight: bodyHeight),
                        nowCell: isToday
                            ? TimeFormatting.minutesFromMidnight(of: now) * cells / 60
                            : nil,
                        visibleMinutes: visibleMinutes
                    )
                    .frame(width: columnWidth, alignment: .trailing)
                }

                VStack(spacing: 0) {
                    if !tabsOnTop {
                        // Held still over the list, which scrolls under it.
                        DayListTabs(selection: $tab)
                            .padding(.horizontal, DayLayout.gutter)
                            .frame(height: tabsHeight, alignment: .bottom)
                            .frame(maxWidth: DayLayout.maxListWidth, alignment: .leading)
                            .frame(maxWidth: .infinity)
                    }
                    scroller
                }
            }
            .frame(height: bodyHeight, alignment: .top)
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
    /// midnight: marked as a band behind the clock, its hours brightened.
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
        .background(alignment: .topLeading) { band }
        .padding(DayLayout.gutter)
    }

    /// The band behind the clock over the hours the list is showing — the
    /// list's scroll position, drawn to the grid's scale. One hour row and
    /// the gap under it are an hour; the band runs between the minutes.
    @ViewBuilder
    private var band: some View {
        if let shown = visibleMinutes {
            let pitch = cellHeight + DayLayout.cellGap
            let top = min(24 * pitch, max(0, shown.lowerBound / 60 * pitch))
            let bottom = min(24 * pitch - DayLayout.cellGap,
                             max(top, shown.upperBound / 60 * pitch))
            // A faint wash, only a little wider than the numerals — it marks
            // where the list is without competing with the grid beside it.
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.white.opacity(0.06))
                .frame(width: DayLayout.labelWidth + 4, height: max(cellHeight, bottom - top))
                .offset(x: -2, y: top)
                .allowsHitTesting(false)
        }
    }

    /// Whether any of this hour is in the band.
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

/// The three lists the Day page's right column switches between.
enum DayListTab: String, CaseIterable, Identifiable {
    case sessions = "Sessions"
    case habits = "Habits"
    case notes = "Notes"

    var id: String { rawValue }
}

/// The tabs over the day's list, as one row of capsules like the Summary
/// page's.
struct DayListTabs: View {
    @Binding var selection: DayListTab

    var body: some View {
        HStack(spacing: 6) {
            ForEach(DayListTab.allCases) { tab in
                Button {
                    selection = tab
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(selection == tab ? Theme.textPrimary : Theme.textSecondary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .frame(height: Theme.controlHeight)
                        .background(Capsule().fill(selection == tab ? Theme.controlHover : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
    }
}

/// The day's right column, one of three lists at a time: the day as a
/// timeline of blocks — what happened, what's under way, and what's still
/// planned; the habits, each with the streak it stands at and a box to tick
/// it off; or everything written on the day, in the order it was.
struct DayEntryList: View {
    let state: AppState
    let day: Date
    let dayKey: String
    let stats: DailyStats?
    var tab: DayListTab = .sessions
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
        VStack(alignment: .leading, spacing: 0) {
            switch tab {
            case .sessions: sessionsList
            case .habits: habitsList
            case .notes: notesList
            }
        }
        .padding(DayLayout.gutter)
    }

    /// The day as blocks. Notes written on their own are the Notes tab's.
    @ViewBuilder
    private var sessionsList: some View {
        let sessions = (stats?.sessionLog ?? []).filter { !$0.isNote }
        let items = DaySummary.dayItems(entries: sessions, wake: wakeDate, bed: bedDate,
                                        planned: planned, active: active)
        if items.isEmpty {
            emptyText("No sessions yet.")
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

    @ViewBuilder
    private var habitsList: some View {
        let habits = state.habitStore.enabledHabits
        if habits.isEmpty {
            emptyText("Add a habit from + to tick it off here.")
        } else {
            // Read once for the whole list: the chips size to the longest
            // of them, and every row would otherwise count its own again.
            let streaks = habits.map { state.habitStore.streak(for: $0.id, asOf: day) }
            let streakWidth = DayLayout.streakWidth(streaks: streaks)
            VStack(alignment: .leading, spacing: DayLayout.listRowGap) {
                ForEach(Array(zip(habits, streaks)), id: \.0.id) { habit, streak in
                    habitRow(habit, streak: streak, streakWidth: streakWidth)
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
                                  sleepNotes: state.sleepStore.entry(for: dayKey)?.notes,
                                  wake: wakeDate)
        if notes.isEmpty {
            emptyText("Nothing written yet. A note added to a session, or on its own, lands here.")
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

    @ViewBuilder
    private func noteRow(_ note: DayNote) -> some View {
        switch note.source {
        case .sleep:
            noteBody(icon: "sun.max", name: "Wakeup", color: Theme.nightBright,
                     time: note.date.map(TimeFormatting.compactClock) ?? "", text: note.text)
                .opensEntry("Edit this day's sleep") { state.openSleepEntry(for: day) }
        case .entry(let entry):
            let kind = DaySummary.kind(of: entry, types: state.sessionTypeStore)
            noteBody(icon: kind.icon, name: kind.name, color: kind.color,
                     time: entry.isNote
                         ? TimeFormatting.compactClock(of: entry.startDate)
                         : TimeFormatting.compactRange(from: entry.startDate, to: entry.endDate),
                     text: note.text)
                .opensEntry("Edit this entry") { state.editReflection(for: entry) }
        }
    }

    /// What a note was written on — its icon, name and time, as a block's
    /// first line — over the note, lined up under the name.
    private func noteBody(icon: String, name: String, color: Color, time: String,
                          text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TypeIcon(symbol: icon, size: 14)
                    .foregroundStyle(color)
                    .frame(width: 16)
                Text(name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(color)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(time)
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Text(text)
                .font(.system(size: 15))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 16 + 8)
        }
        .contentShape(Rectangle())
    }

    /// Minutes from this day's midnight — past 1440 for an evening that ran
    /// over into the next day, so the grid's band stops at its foot.
    private func minute(of date: Date) -> Double {
        date.timeIntervalSince(day) / 60
    }


    /// When this day's sleep entry says the day started, or nil before one
    /// has been written.
    private var wakeDate: Date? {
        guard let wakeMinutes = state.sleepStore.entry(for: dayKey)?.wakeMinutes else { return nil }
        return day.addingTimeInterval(Double(wakeMinutes) * 60)
    }

    /// When this day ended in sleep — credited back retroactively by the NEXT
    /// day's entry, so it appears once that morning is logged.
    private var bedDate: Date? {
        guard let retro = state.sleepStore.retroBedtime(forDayKey: dayKey) else { return nil }
        return day.addingTimeInterval(Double(retro.minutes) * 60)
    }

    // MARK: - Timeline

    @ViewBuilder
    private func timelineRow(_ row: DayTimelineRow) -> some View {
        switch row.kind {
        case .gap(let isFuture): gapRow(row, isFuture: isFuture)
        case .now: nowRow(row.start)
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
        DayBlock(icon: icon, name: name, color: color,
                 trailing: TimeFormatting.durationLabel(minutes: Int(row.minutes.rounded())),
                 time: DayTimelineLayout.showsTime(minutes: row.minutes)
                     ? TimeFormatting.compactRange(from: start, to: end) : nil,
                 height: DayTimelineLayout.height(of: row), style: style, hasNote: hasNote)
    }

    /// A night's length, for the wakeup that ends it or the bedtime that
    /// starts it. Nil until both ends of it are logged.
    private func nightLength(dayKey: String) -> String? {
        state.sleepStore.nightDuration(forDayKey: dayKey).map(TimeFormatting.durationLabel)
    }

    /// Time with nothing logged in it: a short spacer saying how long, lined
    /// up with the blocks' names. Ahead of the clock it's time still free.
    private func gapRow(_ row: DayTimelineRow, isFuture: Bool) -> some View {
        let length = TimeFormatting.durationLabel(minutes: Int(row.minutes.rounded()))
        return HStack(spacing: 8) {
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

    /// The clock, between what's happened and what's planned.
    private func nowRow(_ now: Date) -> some View {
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
        let config = block.typeId.flatMap { state.sessionTypeStore.displayConfig(for: $0) }
        let isAway = block.eventKind?.isAway ?? false
        return self.block(icon: config?.icon ?? (isAway ? "mappin.and.ellipse" : "calendar"),
                          name: isAway ? "\(block.title) · out" : block.title,
                          color: config?.color ?? Theme.textSecondary, row: row,
                          from: block.start, to: block.end, style: .planned)
            .accessibilityLabel("Planned: \(block.title)")
    }

    /// The session running now: a block to its target length, filling down
    /// as it goes. Opening it opens the session.
    @ViewBuilder
    private func activeBlock(_ session: Session, row: DayTimelineRow) -> some View {
        if let config = state.sessionTypeStore.displayConfig(for: session.typeId) {
            block(icon: config.icon, name: config.name, color: config.color, row: row,
                  from: session.startDate, to: row.end,
                  style: .active(progress: (now ?? Date()).timeIntervalSince(session.startDate)
                                     / max(1, row.end.timeIntervalSince(session.startDate))))
                .opensEntry("Open the running session") { state.activePanel = .activeSession }
                .accessibilityLabel("Running now: \(config.name)")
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

    // MARK: - Habits

    /// One habit on this day: the box that ticks it off, and the streak it
    /// stands at — in its own colour, dim at zero, like the Habit page's. The
    /// chip takes the column's width rather than its own, so one habit's
    /// two-digit run doesn't push that row's checkbox out of line.
    private func habitRow(_ habit: Habit, streak: Int, streakWidth: CGFloat) -> some View {
        HStack(spacing: DayLayout.iconGap) {
            TypeIcon(symbol: habit.icon, size: DayLayout.iconWidth)
                .foregroundStyle(habit.color)
                .frame(width: DayLayout.iconWidth)
            Text(habit.name)
                .font(.system(size: 15))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 12)
            CheckBox(isOn: Binding(
                get: { state.habitStore.isCompleted(habit.id, on: dayKey) },
                set: { state.habitStore.setCompleted($0, habitId: habit.id, on: dayKey) }
            ), tint: habit.color)
            Text("\(streak)")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(streak > 0 ? Theme.onFill : Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: streakWidth, height: DayLayout.habitBoxSize)
                .background(streak > 0 ? habit.color : Theme.chip)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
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

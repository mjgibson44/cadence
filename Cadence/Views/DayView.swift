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
    /// would simply be missing.
    static let minCellHeight: CGFloat = 9
    static let maxCellHeight: CGFloat = 20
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

    /// The cell height that fits all 24 hours into the page, grown to fill it.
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

    /// The finer grain only while the list still has room to read.
    static func cells(pageWidth: CGFloat) -> Int {
        pageWidth - timelineColumnWidth(cells: fineCells) >= minListWidth
            ? fineCells : coarseCells
    }
}

/// The Day page: one day at a time — the day's 24 hours down the left, and
/// everything it holds down the right. The bar at the top says which day it
/// is and steps between them: on the phone, a strip of the last two weeks.
struct DayView: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            #if os(iOS)
            DayStrip(state: state)
            #else
            DateNavBar(
                title: state.isSelectedDayToday
                    ? "Today"
                    : state.selectedDay.formatted(.dateTime.month(.abbreviated).day()),
                subtitle: state.isSelectedDayToday
                    ? nil
                    : state.selectedDay.formatted(.dateTime.weekday(.abbreviated)),
                canGoForward: !state.isSelectedDayToday,
                selection: state.selectedDay,
                onBack: { state.stepDay(by: -1) },
                onForward: { state.stepDay(by: 1) },
                onPick: { state.selectDay($0) }
            )
            #endif

            PeriodPage { size in
                // Periodic so the grid's running session and its meetings
                // creep forward without any interaction.
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    DayColumns(state: state, day: state.selectedDay,
                               pageWidth: size.width, viewportHeight: size.height,
                               now: context.date)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The day's two columns: the whole day's grid on the left, always in view,
/// and the day's list on the right, which scrolls under it when there's more
/// than a page of it. The rule between them runs the height of the page, not
/// of its content, so a quiet day still reads as two columns.
struct DayColumns: View {
    let state: AppState
    let day: Date
    let pageWidth: CGFloat
    /// The page's height: what the grid sizes its rows to fit, and what the
    /// divider spans.
    var viewportHeight: CGFloat = 900
    var now: Date = Date()
    /// Snapshots render nothing inside a ScrollView, so they turn it off and
    /// take the list at its full height.
    var scrolls: Bool = true

    var body: some View {
        let cells = DayLayout.cells(pageWidth: pageWidth)
        let columnWidth = DayLayout.timelineColumnWidth(cells: cells)
        let dayKey = DayRows.key(for: day)
        // Today's log lives on `today` and is only folded into `allDays` when
        // it saves, so read it from there rather than from the history.
        let stats = state.statsStore.today.date == dayKey
            ? state.statsStore.today
            : state.statsStore.allDays.first { $0.date == dayKey }
        let isToday = day == Calendar.current.startOfDay(for: now)

        HStack(alignment: .top, spacing: 0) {
            DayHourGrid(
                cellColors: DaySummary.gridColors(state: state, day: day, stats: stats,
                                                  isToday: isToday, cellsPerHour: cells, now: now),
                cells: cells,
                cellHeight: DayLayout.cellHeight(viewportHeight: viewportHeight),
                nowCell: isToday
                    ? TimeFormatting.minutesFromMidnight(of: now) * cells / 60
                    : nil
            )
            .frame(width: columnWidth, alignment: .trailing)

            // Capped, then centred in whatever the timeline column left: the
            // rows keep their width on a wide window instead of stretching,
            // and the scroller still runs down the page's right edge.
            let list = DayEntryList(state: state, day: day, dayKey: dayKey, stats: stats,
                                    planned: isToday ? (state.todayPlan?.blocks ?? []).filter { $0.end > now } : [],
                                    active: isToday ? state.activeSession : nil)
                .frame(maxWidth: DayLayout.maxListWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
            if scrolls {
                ScrollView { list }
            } else {
                list
            }
        }
        .frame(height: viewportHeight, alignment: .top)
        // Drawn over the pair rather than between them, so it spans the whole
        // page height however short either column is.
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Theme.divider)
                .frame(width: 1)
                .offset(x: columnWidth)
        }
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
        if clock == 12 || clock == 6 {
            Text("\(clock)")
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .fixedSize()
        } else {
            let size: CGFloat = (clock == 3 || clock == 9) ? 4 : 2
            Circle()
                .fill(Theme.textTertiary)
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

/// The day's right column: everything logged on it in the order it happened,
/// then — under a rule — the habits, each with the streak it stands at and a
/// box to tick it off.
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

    var body: some View {
        let items = DaySummary.dayItems(entries: stats?.sessionLog ?? [],
                                        wake: wakeDate, bed: bedDate, planned: planned, active: active)
        let habits = state.habitStore.enabledHabits
        VStack(alignment: .leading, spacing: 0) {
            if items.isEmpty {
                Text("No sessions yet.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textSecondary)
            } else {
                VStack(alignment: .leading, spacing: DayLayout.listRowGap) {
                    ForEach(items) { item in
                        switch item {
                        case .wakeup(let wake): wakeupRow(wake)
                        case .bedtime(let bed): bedtimeRow(bed)
                        case .planned(let block): plannedRow(block)
                        case .active(let session): activeRow(session)
                        case .entry(let entry): entryRow(entry)
                        }
                    }
                }
            }

            if !habits.isEmpty {
                // Read once for the whole list: the chips size to the longest
                // of them, and every row would otherwise count its own again.
                let streaks = habits.map { state.habitStore.streak(for: $0.id, asOf: day) }
                let streakWidth = DayLayout.streakWidth(streaks: streaks)
                Rectangle().fill(Theme.divider).frame(height: 1)
                    .padding(.vertical, 22)
                VStack(alignment: .leading, spacing: DayLayout.listRowGap) {
                    ForEach(Array(zip(habits, streaks)), id: \.0.id) { habit, streak in
                        habitRow(habit, streak: streak, streakWidth: streakWidth)
                    }
                }
            }
        }
        .padding(DayLayout.gutter)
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

    // MARK: - The row scaffold

    /// One line of the day: its icon, the time it happened, and what it was
    /// out at the right edge. Anything it has to add — the answers it was
    /// given, the note written on it — follows underneath, indented to the
    /// time so the column of times stays unbroken.
    private func listRow(icon: String, iconColor: Color, time: String,
                         name: String, nameColor: Color,
                         details: [String] = []) -> some View {
        VStack(alignment: .leading, spacing: DayLayout.detailGap) {
            HStack(spacing: DayLayout.iconGap) {
                TypeIcon(symbol: icon, size: DayLayout.iconWidth)
                    .foregroundStyle(iconColor)
                    .frame(width: DayLayout.iconWidth)
                Text(time)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 12)
                Text(name)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(nameColor)
                    .lineLimit(1)
            }
            ForEach(details.indices, id: \.self) { index in
                Text(details[index])
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, DayLayout.iconWidth + DayLayout.iconGap)
            }
        }
        .contentShape(Rectangle())
    }

    // MARK: - Entries

    private func entryRow(_ entry: SessionEntry) -> some View {
        let kind = DaySummary.kind(of: entry, types: state.sessionTypeStore)
        let notes = entry.reflection?.trimmedNotes ?? ""
        return listRow(icon: kind.icon, iconColor: kind.color,
                       time: entry.isNote
                           ? TimeFormatting.compactClock(of: entry.startDate)
                           : TimeFormatting.compactRange(from: entry.startDate, to: entry.endDate),
                       name: kind.name, nameColor: kind.color,
                       details: notes.isEmpty ? [] : [notes])
            .opensEntry("Edit this entry") { state.editReflection(for: entry) }
    }

    /// A block still to come from today's plan, as the row it will be once
    /// it's happened — the type's icon and colour, its times — at half
    /// strength, so planned never reads as done.
    private func plannedRow(_ block: PlannedBlock) -> some View {
        let config = block.typeId.flatMap { state.sessionTypeStore.displayConfig(for: $0) }
        let isAway = block.eventKind?.isAway ?? false
        let color = config?.color ?? Theme.textSecondary
        return listRow(icon: config?.icon ?? (isAway ? "mappin.and.ellipse" : "calendar"),
                       iconColor: color,
                       time: TimeFormatting.compactRange(from: block.start, to: block.end),
                       name: isAway ? "\(block.title) · out" : block.title,
                       nameColor: color)
            .opacity(0.5)
            .accessibilityLabel("Planned: \(block.title)")
    }

    /// The session running now: the row it will be once it's logged, on a
    /// wash of its colour so it reads as the one under way. Opening it opens
    /// the session.
    @ViewBuilder
    private func activeRow(_ session: Session) -> some View {
        if let config = state.sessionTypeStore.displayConfig(for: session.typeId) {
            listRow(icon: config.icon, iconColor: config.color,
                    time: TimeFormatting.compactRange(from: session.startDate, to: session.targetEndDate),
                    name: config.name, nameColor: config.color)
                // Drawn outside the row, so its text stays on the column's
                // edges like every other row's.
                .background(
                    RoundedRectangle(cornerRadius: Theme.radius)
                        .fill(config.color.opacity(0.16))
                        .padding(.horizontal, -10)
                        .padding(.vertical, -7)
                )
                .opensEntry("Open the running session") { state.activePanel = .activeSession }
                .accessibilityLabel("Running now: \(config.name)")
        }
    }

    /// The morning's wakeup, synthesized from the day's sleep entry, with what
    /// was written about the night beneath it. Opening it opens that entry.
    private func wakeupRow(_ wake: Date) -> some View {
        let notes = state.sleepStore.entry(for: dayKey)?
            .notes.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return listRow(icon: "sun.max", iconColor: Theme.nightBright,
                       time: TimeFormatting.compactClock(of: wake),
                       name: "Wakeup", nameColor: Theme.nightBright,
                       details: notes.isEmpty ? [] : [notes])
            .opensEntry("Edit this day's sleep") { state.openSleepEntry(for: day) }
    }

    /// The evening's bedtime, credited back by the following day's sleep
    /// entry. Opening it opens the entry it came from — the next morning's.
    private func bedtimeRow(_ bed: Date) -> some View {
        listRow(icon: "moon", iconColor: Theme.nightBright,
                time: TimeFormatting.compactClock(of: bed),
                name: "Sleep", nameColor: Theme.nightBright)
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

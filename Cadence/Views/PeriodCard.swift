import SwiftUI

/// Which page a summary card is drawn for. All three show the same things in
/// the same order; they differ in how much room a day's label needs, how many
/// habit columns fit, whether the day rows break into weeks, and — for a year,
/// whose habit cells would be a third of a point wide — whether the habits are
/// drawn as cells at all.
enum PeriodKind {
    case week, month, year

    /// A week names its days with one letter; the longer periods write the
    /// date, since thirty letters in a column say nothing about which day is
    /// which.
    var writesDates: Bool { self != .week }
    /// The longer periods break their day rows into weeks.
    var breaksIntoWeeks: Bool { self != .week }
}

/// Shared geometry for the Week and Month cards, matched to the Day page's
/// column so the pages read as one system.
struct PeriodLayout {
    let kind: PeriodKind
    let pageWidth: CGFloat

    static let maxContentWidth = DaySummaryLayout.maxContentWidth
    /// Air above and below a card's content, the same as a day's.
    static let edgePad = DaySummaryLayout.dayEdgePad
    /// Every line in a card ends in a pair of value columns pinned to the
    /// right of its block: the sleep and habit totals above, each habit's
    /// days and streak below. Sized per row kind — the stat values carry
    /// their unit word and the habit figures don't — so each pair reads as a
    /// pair while both end on the same edge.
    static let totalColumnWidth: CGFloat = 118
    static let avgColumnWidth: CGFloat = 100
    static let streakColumnWidth: CGFloat = 46
    /// A habit's period: one cell per day, drawn as the day timelines' own
    /// ticks — same width, height and gap — so the cells read as a strip of
    /// the same grid rather than a chart of their own.
    static let cellGap = TimelineGrain.tickGap
    /// Between the two value columns.
    static let valueGap: CGFloat = 12
    static let statRowGap: CGFloat = 12
    /// Between a day's label and its timeline.
    static let dayLabelGap: CGFloat = 14
    static let dayRowGap: CGFloat = 9
    /// The extra air a month puts in front of each Monday, so a wall of day
    /// rows reads as weeks instead of one column of thirty.
    static let weekBreakGap: CGFloat = 12
    /// Between the card's blocks — the stats, the habits, the day rows, the
    /// words.
    static let sectionGap: CGFloat = 34
    static let habitRowGap: CGFloat = 8
    /// Between the word chips under the day rows.
    static let chipGap: CGFloat = 8
    /// Between the card's two columns, when it has room for two.
    static let columnGap: CGFloat = 56
    /// What one column needs for a label and both value columns; under it the
    /// card runs everything down a single column instead.
    static let minColumnWidth: CGFloat = 290

    var contentWidth: CGFloat {
        DaySummaryLayout.contentWidth(pageWidth: pageWidth)
    }

    /// The day label column: one letter, or the date it falls on.
    var dayLabelWidth: CGFloat {
        kind.writesDates ? 38 : 18
    }

    /// A year's habit bar: one unbroken run of the days it was kept, since a
    /// cell per day would be a third of a point wide.
    static let habitBarHeight: CGFloat = 20
    /// Between a habit's line and the bar under it, and between habits.
    static let habitBarGap: CGFloat = 8
    static let habitBlockGap: CGFloat = 18
    /// The session table's two value columns.
    static let barColumnMax: CGFloat = 240
    static let barColumnMin: CGFloat = 90
    /// What a session type's name keeps before the bars take the rest.
    static let typeNameWidth: CGFloat = 150
    /// Between the table's rows, and under its column headings.
    static let tableRowGap: CGFloat = 8
    static let tableHeaderGap: CGFloat = 10
    /// The figure sits in this much room at the right end of its bar.
    static let barFigureWidth: CGFloat = 52

    /// One of the table's two value columns.
    var barColumnWidth: CGFloat {
        min(Self.barColumnMax,
            max(Self.barColumnMin, (contentWidth - Self.typeNameWidth - Self.valueGap) / 2))
    }

    /// How many days one column of the table averages over: a day on a week's
    /// card, a week on a month's, a month on a year's.
    func averageUnitDays(periodDays: Int) -> Double {
        switch kind {
        case .week: 1
        case .month: 7
        case .year: Double(periodDays) / 12
        }
    }

    /// What that column is called.
    var averageColumnLabel: String {
        switch kind {
        case .week: "Daily avg"
        case .month: "Weekly avg"
        case .year: "Monthly avg"
        }
    }

    /// What's left for a day's timeline after its label.
    var timelineWidth: CGFloat {
        max(60, contentWidth - dayLabelWidth - Self.dayLabelGap)
    }

    /// One tick of the day timelines under the habits, which is what a
    /// habit's day cell is drawn as.
    var cellWidth: CGFloat {
        let step = TimelineGrain.step(forWidth: timelineWidth)
        let count = (TimelineGrain.windowEndMinutes - TimelineGrain.windowStartMinutes) / step
        return max(TimelineGrain.minTickWidth,
                   TimelineGrain.tickWidth(forWidth: timelineWidth, count: count))
    }

    /// A habit's cells and the gaps between them — one cell per day, drawn at
    /// the width and spacing of the day timelines' ticks below them, whether
    /// that's a week of days or a month of them.
    func gridWidth(days: Int) -> CGFloat {
        CGFloat(days) * cellWidth + CGFloat(max(0, days - 1)) * Self.cellGap
    }

    /// One column system for the whole card: Sleep and Habits sit in the same
    /// columns the habits below them do, so every line's values land on the
    /// same edges. A month's habit strip is a month long and a year's is a
    /// full-width bar, so both always take the whole width — and the stats
    /// stack with them.
    var columns: Int {
        guard kind == .week else { return 1 }
        return (contentWidth - Self.columnGap) / 2 >= Self.minColumnWidth ? 2 : 1
    }

    var columnWidth: CGFloat {
        columns == 2 ? (contentWidth - Self.columnGap) / 2 : contentWidth
    }
}

/// One period's body: the sleep and habit totals, every habit's run of days,
/// the days themselves as full-day timelines on a shared 24-hour axis, and
/// the words the period came in for. The header bar above it carries the
/// date range. Shared by the Week and Month pages, which differ only in the
/// `kind` they pass.
struct PeriodCard: View {
    let state: AppState
    let kind: PeriodKind
    let period: PeriodRow
    /// dayKey → that day's stats, built once for the whole card.
    let statsByDay: [String: DailyStats]
    let pageWidth: CGFloat
    var now: Date = Date()

    private var layout: PeriodLayout {
        PeriodLayout(kind: kind, pageWidth: pageWidth)
    }

    var body: some View {
        let stats = PeriodSummary.stats(period: period, habitStore: state.habitStore,
                                        sleepStore: state.sleepStore, today: now)
        VStack(alignment: .leading, spacing: 0) {
            statBlock(stats)

            if !stats.habits.isEmpty {
                habitGrid(stats)
                    .padding(.top, PeriodLayout.sectionGap)
            }

            let types = PeriodSummary.typeStats(
                period: period, statsByDay: statsByDay,
                averageOver: layout.averageUnitDays(periodDays: period.days.count), today: now
            )
            if !types.isEmpty {
                sessionTable(types, stats: stats)
                    .padding(.top, PeriodLayout.sectionGap)
            }

            // Never on a year: its typical day says what 365 rows of them
            // would.
            if kind != .year {
                dayRows
                    .padding(.top, PeriodLayout.sectionGap)
            }

            let mentions = PeriodSummary.mentions(period: period, statsByDay: statsByDay,
                                                  sleepStore: state.sleepStore)
            if !mentions.isEmpty {
                mentionChips(mentions)
                    .padding(.top, PeriodLayout.sectionGap)
            }
        }
        // Pinned to the column rather than sized by its children: a long
        // label or an unwrapped sentence would otherwise widen the card and
        // it would centre itself against that instead of the page.
        .frame(width: layout.contentWidth, alignment: .leading)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        // The same air at both ends of the card.
        .padding(.vertical, PeriodLayout.edgePad)
    }

    // MARK: - Stat rows

    /// Sleep and Habits: side by side in the card's two columns when the
    /// window has room for them, stacked when it doesn't.
    @ViewBuilder
    private func statBlock(_ stats: PeriodStats) -> some View {
        let width = layout.columnWidth
        if layout.columns == 2, stats.habitCount > 0 {
            HStack(alignment: .top, spacing: PeriodLayout.columnGap) {
                sleepRow(stats).frame(width: width, alignment: .leading)
                habitsRow(stats).frame(width: width, alignment: .leading)
                Spacer(minLength: 0)
            }
        } else {
            VStack(alignment: .leading, spacing: PeriodLayout.statRowGap) {
                sleepRow(stats).frame(width: width, alignment: .leading)
                if stats.habitCount > 0 {
                    habitsRow(stats).frame(width: width, alignment: .leading)
                }
            }
        }
    }

    private func sleepRow(_ stats: PeriodStats) -> some View {
        statRow(label: "Sleep",
                total: stats.sleepNights == 0 ? "—"
                    : TimeFormatting.sleepHours(minutes: stats.totalSleepMinutes),
                average: stats.averageSleepMinutes.map(TimeFormatting.sleepHours) ?? "—")
    }

    private func habitsRow(_ stats: PeriodStats) -> some View {
        statRow(label: "Habits",
                total: "\(stats.habitsCompleted)/\(stats.habitsPossible)",
                average: "\(PeriodSummary.averageLabel(stats.averageHabits))/\(stats.habitCount)")
    }

    /// One stat line: its name on the left, then the two figures together at
    /// the right of the column — the same place a habit's days and streak sit.
    private func statRow(label: String, total: String, average: String) -> some View {
        HStack(spacing: 0) {
            Text(label)
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            statValue(total, unit: "Total")
                .frame(width: PeriodLayout.totalColumnWidth, alignment: .trailing)
            statValue(average, unit: "Avg")
                .frame(width: PeriodLayout.avgColumnWidth, alignment: .trailing)
                .padding(.leading, PeriodLayout.valueGap)
        }
    }

    /// A figure and the word that qualifies it — the figure carries the
    /// weight, the word stays quiet.
    private func statValue(_ value: String, unit: String) -> some View {
        HStack(spacing: 7) {
            Text(value)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text(unit)
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
        }
        .lineLimit(1)
        .fixedSize()
    }

    // MARK: - Habits

    /// Every habit the period was tracking, laid out in the card's columns:
    /// the habit on the left, then its days and its streak, landing on the
    /// same edges as the totals above. Nothing labels the block — the cells
    /// say what it is.
    @ViewBuilder
    private func habitGrid(_ stats: PeriodStats) -> some View {
        let habits = state.habitStore.enabledHabits
        let byId = Dictionary(uniqueKeysWithValues: stats.habits.map { ($0.id, $0) })
        if kind == .year {
            VStack(alignment: .leading, spacing: PeriodLayout.habitBlockGap) {
                ForEach(habits) { habit in
                    if let stat = byId[habit.id] {
                        habitBar(habit, stat: stat)
                    }
                }
            }
        } else {
            let columns = layout.columns
            let width = layout.columnWidth
            VStack(alignment: .leading, spacing: PeriodLayout.habitRowGap) {
                ForEach(Array(stride(from: 0, to: habits.count, by: columns)), id: \.self) { start in
                    HStack(spacing: PeriodLayout.columnGap) {
                        ForEach(habits[start..<min(start + columns, habits.count)]) { habit in
                            if let stat = byId[habit.id] {
                                habitCell(habit, stat: stat)
                                    .frame(width: width, alignment: .leading)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    /// One habit's year: the habit and the two streaks that matter over that
    /// long — where it stands now, and the best run it managed — over one
    /// unbroken bar of the days it was kept. A year of cells would be a third
    /// of a point each; the bar says the same thing at a glance.
    private func habitBar(_ habit: Habit, stat: PeriodHabitStat) -> some View {
        VStack(alignment: .leading, spacing: PeriodLayout.habitBarGap) {
            HStack(spacing: 0) {
                HStack(spacing: 7) {
                    TypeIcon(symbol: habit.icon, size: 15)
                        .foregroundStyle(habit.color)
                    Text(habit.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                .layoutPriority(1)
                Spacer(minLength: 8)
                streakFigure("Current", value: stat.streak, color: habit.color)
                streakFigure("Longest", value: stat.longest, color: habit.color)
                    .padding(.leading, PeriodLayout.columnGap / 2)
            }
            runBar(days: stat.days, color: habit.color)
        }
    }

    /// A named streak and its chip — the same chip the shorter cards close
    /// their habit rows with, dim at zero.
    private func streakFigure(_ label: String, value: Int, color: Color) -> some View {
        HStack(spacing: PeriodLayout.valueGap) {
            Text(label)
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .fixedSize()
            Text("\(value)")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(value > 0 ? Theme.onFill : Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 8)
                .frame(minWidth: 34, minHeight: DaySummaryLayout.cellHeight)
                .background(value > 0 ? color : Theme.cellEmpty)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
    }

    /// The days of the period as one bar: the track is the whole period, and
    /// every run of days kept is drawn as one block of it, edge to edge. A
    /// single day still shows — a hairline the width of one day of the year.
    private func runBar(days: [Bool], color: Color) -> some View {
        let width = layout.contentWidth
        let dayWidth = width / CGFloat(max(1, days.count))
        return ZStack(alignment: .leading) {
            ForEach(PeriodCard.runs(in: days), id: \.start) { run in
                Rectangle()
                    .fill(color)
                    .frame(width: CGFloat(run.length) * dayWidth)
                    .offset(x: CGFloat(run.start) * dayWidth)
            }
        }
        .frame(width: width, height: PeriodLayout.habitBarHeight, alignment: .leading)
        .background(Theme.cellEmpty)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }

    /// The runs of days a habit was kept, as (first day, length) pairs.
    static func runs(in days: [Bool]) -> [(start: Int, length: Int)] {
        var runs: [(start: Int, length: Int)] = []
        var index = 0
        while index < days.count {
            guard days[index] else {
                index += 1
                continue
            }
            var end = index + 1
            while end < days.count, days[end] { end += 1 }
            runs.append((index, end - index))
            index = end
        }
        return runs
    }

    /// One habit's period: the habit itself on the left, then its days as
    /// cells — filled in the habit's colour on the days it was kept — then
    /// the streak it stood at, in its colour, dim at zero, like the Habit
    /// page's streak row, closing the row.
    private func habitCell(_ habit: Habit, stat: PeriodHabitStat) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                TypeIcon(symbol: habit.icon, size: 15)
                    .foregroundStyle(habit.color)
                Text(habit.name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            // Ahead of the spacer: without this the names took whatever was
            // left over and the longer ones rendered a size smaller than
            // their neighbours.
            .layoutPriority(1)
            Spacer(minLength: 8)
            dayCells(habit, stat: stat)
                .frame(width: layout.gridWidth(days: stat.days.count), alignment: .trailing)
            Text("\(stat.streak)")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(stat.streak > 0 ? Theme.onFill : Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 8)
                .frame(minWidth: 44, minHeight: DaySummaryLayout.cellHeight)
                .background(stat.streak > 0 ? habit.color : Theme.cellEmpty)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                .frame(width: PeriodLayout.streakColumnWidth, alignment: .trailing)
                .padding(.leading, PeriodLayout.valueGap)
        }
    }

    /// A habit's days, in the order the rows below them run: the habit's
    /// colour where it was kept, an empty timeline cell where it wasn't. Days
    /// kept back to back merge into one bar the way the Habit page's streaks
    /// do, so a run reads as a run rather than as separate days. The days the
    /// period hasn't reached yet are empty like any other day it wasn't kept —
    /// the same thing the day timelines do with them.
    private func dayCells(_ habit: Habit, stat: PeriodHabitStat) -> some View {
        let cellWidth = layout.cellWidth
        let radius = min(Theme.radius, cellWidth / 2)
        return HStack(spacing: PeriodLayout.cellGap) {
            ForEach(Array(stat.days.enumerated()), id: \.offset) { index, done in
                let joinedBefore = done && index > 0 && stat.days[index - 1]
                let joinedAfter = done && index + 1 < stat.days.count && stat.days[index + 1]
                UnevenRoundedRectangle(cornerRadii: RectangleCornerRadii(
                    topLeading: joinedBefore ? 0 : radius,
                    bottomLeading: joinedBefore ? 0 : radius,
                    bottomTrailing: joinedAfter ? 0 : radius,
                    topTrailing: joinedAfter ? 0 : radius
                ))
                .fill(done ? habit.color : Theme.cellEmpty)
                .frame(width: cellWidth, height: DaySummaryLayout.cellHeight)
                .overlay(alignment: .leading) {
                    if joinedBefore {
                        // Overlaps a point into the cells at *both* ends:
                        // butting shapes exactly leaves a seam wherever an
                        // edge lands on a fractional pixel.
                        Rectangle()
                            .fill(habit.color)
                            .frame(width: PeriodLayout.cellGap + 2,
                                   height: DaySummaryLayout.cellHeight)
                            .offset(x: -PeriodLayout.cellGap - 1)
                    }
                }
            }
        }
    }

    // MARK: - Sessions

    /// Every session type the period held any of, with what it averaged and
    /// what it came to. Each column is drawn against its own biggest figure,
    /// so the bars rank the types against each other; against a fixed budget
    /// — a full eight-hour day of one thing — every real figure came out at
    /// the same sliver, which said nothing.
    private func sessionTable(_ types: [PeriodTypeStat], stats: PeriodStats) -> some View {
        let width = layout.barColumnWidth
        let averageMax = Double(types.map(\.averageMinutes).max() ?? 0)
        let totalMax = Double(types.map(\.totalMinutes).max() ?? 0)
        return VStack(alignment: .leading, spacing: PeriodLayout.tableRowGap) {
            HStack(spacing: PeriodLayout.valueGap) {
                Spacer(minLength: 8)
                columnHeading(layout.averageColumnLabel, width: width)
                columnHeading("Total hrs", width: width)
            }
            .padding(.bottom, PeriodLayout.tableHeaderGap - PeriodLayout.tableRowGap)

            ForEach(types) { type in
                let config = state.sessionTypeStore.displayConfig(for: type.id)
                let color = config?.color ?? Theme.chipPressed
                HStack(spacing: PeriodLayout.valueGap) {
                    HStack(spacing: 7) {
                        TypeIcon(symbol: config?.icon ?? "clock", size: 15)
                        Text(config?.name ?? type.id.capitalized)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(color)
                    .layoutPriority(1)
                    Spacer(minLength: 8)
                    valueBar(minutes: type.averageMinutes, of: averageMax,
                             color: color, width: width)
                    valueBar(minutes: type.totalMinutes, of: totalMax,
                             color: color, width: width)
                }
            }
        }
    }

    private func columnHeading(_ label: String, width: CGFloat) -> some View {
        Text(label)
            .font(.system(size: 15))
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
            .frame(width: width, alignment: .leading)
    }

    /// One figure as a bar: the fill is the figure's share of the biggest in
    /// its column, and the hours are written at the right-hand end, off the
    /// fill, so a small figure can draw as a small bar instead of being
    /// widened to carry its own label. The figure turns dark on the fill when
    /// a long bar reaches it.
    private func valueBar(minutes: Int, of maxMinutes: Double,
                          color: Color, width: CGFloat) -> some View {
        let fraction = maxMinutes > 0 ? min(1, Double(minutes) / maxMinutes) : 0
        let fill = minutes > 0 ? width * fraction : 0
        let reachesFigure = fill > width - PeriodLayout.barFigureWidth
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: Theme.radius)
                .fill(Theme.cellEmpty)
            if fill > 0 {
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(color)
                    .frame(width: fill)
            }
            Text(PeriodSummary.averageLabel(Double(minutes) / 60))
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(minutes == 0 ? Theme.textSecondary
                                 : (reachesFigure ? Theme.onFill : Theme.textPrimary))
                .lineLimit(1)
                .frame(width: width - 20, alignment: .trailing)
                .padding(.horizontal, 10)
        }
        .frame(width: width, height: DaySummaryLayout.cellHeight)
    }

    // MARK: - Day rows

    /// Every day of the period, on the same 24-hour axis as the Day page's
    /// timelines. A month puts extra air in front of each Monday, so the stack
    /// reads as weeks.
    private var dayRows: some View {
        VStack(alignment: .leading, spacing: PeriodLayout.dayRowGap) {
            ForEach(Array(period.days.enumerated()), id: \.element.id) { index, day in
                dayRow(day)
                    .padding(.top, kind.breaksIntoWeeks && index > 0 && day.startsWeek
                             ? PeriodLayout.weekBreakGap : 0)
            }
        }
    }

    private func dayRow(_ day: DayRow) -> some View {
        HStack(spacing: PeriodLayout.dayLabelGap) {
            dayLabel(day)
                .frame(width: layout.dayLabelWidth, alignment: .leading)
            DayBlocksTimeline(
                blockColors: DaySummary.blockColors(state: state, dayKey: day.key,
                                                    stats: statsByDay[day.key],
                                                    isToday: day.isToday, now: now),
                width: layout.timelineWidth,
                nowMinutes: day.isToday ? TimeFormatting.minutesFromMidnight(of: now) : nil
            )
        }
    }

    /// A week names its days with the one letter it has room for; the longer
    /// periods write the date, since thirty letters in a column say nothing
    /// about which day is which.
    @ViewBuilder
    private func dayLabel(_ day: DayRow) -> some View {
        if !kind.writesDates {
            Text(day.weekdayLetter)
                .font(.system(size: 15, weight: day.isToday ? .bold : .regular))
                .foregroundStyle(day.isToday ? Theme.textPrimary : Theme.textSecondary)
        } else {
            HStack(spacing: 6) {
                Text("\(day.dayNumber)")
                    .font(.system(size: 14, weight: day.isToday ? .bold : .regular))
                    .foregroundStyle(day.isToday ? Theme.textPrimary : Theme.textSecondary)
                    // Left in its column, so the 1st sits on the same edge as
                    // the 31st; the fixed width keeps the weekday letters
                    // lined up behind it either way.
                    .frame(width: 18, alignment: .leading)
                Text(day.weekdayLetter)
                    .font(.system(size: 14))
                    .foregroundStyle(day.isToday ? Theme.textSecondary : Theme.textTertiary)
            }
            .lineLimit(1)
            .fixedSize()
        }
    }

    // MARK: - What the period was said to be

    /// The words the period came in for, most-said first: the feelings and
    /// symptoms picked after sessions, what was eaten and how it sat, the
    /// nights' symptoms. Each chip carries its count and the colour of where
    /// it came from, so a heavy stretch reads at a glance without opening a
    /// single day.
    private func mentionChips(_ mentions: PeriodMentions) -> some View {
        FlowLayout(spacing: PeriodLayout.chipGap) {
            ForEach(mentions.chips) { mention in
                chip(word: mention.word, count: mention.count,
                     icon: Self.icon(for: mention.kind))
            }
            if mentions.hidden > 0 {
                // The rarest words, crowded off the end — counted rather than
                // quietly dropped, so the row never reads as the whole list.
                Text("+\(mentions.hidden) more")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Theme.cellEmpty)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
            }
        }
        .frame(width: layout.contentWidth, alignment: .leading)
    }

    /// One chip, in a single quiet colour: the icon says where the word came
    /// from, so colouring it as well made a row of chips read as a paint
    /// chart rather than a list.
    private func chip(word: String, count: Int, icon: String) -> some View {
        HStack(spacing: 7) {
            TypeIcon(symbol: icon, size: 13)
            Text(word)
                .font(.system(size: 14))
            Text("\(count)")
                .font(.system(size: 14, weight: .bold))
        }
        .foregroundStyle(Self.chipInk)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        // The timelines' empty-cell fill: the chips sit right under the day
        // rows and read as the same material.
        .background(Theme.cellEmpty)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }

    /// A word wears the icon of wherever it was said — the same pairs the day
    /// list uses for its rows.
    private static func icon(for kind: PeriodMentionKind) -> String {
        switch kind {
        case .feeling: "heart"
        case .health: "exclamationmark.triangle"
        case .food: "drop"
        case .sleep: "moon"
        case .mood: "face.smiling"
        }
    }

    /// A step down from white: the chips are a footnote to the period, not a
    /// headline.
    private static let chipInk = Color.white.opacity(0.8)
}

import SwiftUI

/// Which page a summary card is drawn for. All three show the same sections
/// in the same order; they differ in how much room a day's label needs,
/// whether the habit columns are named by weekday, whether the day rows break
/// into weeks, and — for a year, whose habit cells would be a third of a point
/// wide — whether the habits are drawn as cells at all.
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
    /// The floor a streak chip sits at; a longer figure widens every chip in
    /// the block rather than just its own.
    static let streakMinWidth: CGFloat = habitCellSize
    /// Between a month's habit cells, which are too many to hold apart at
    /// the width the rows are held apart.
    static let cellGap = TimelineGrain.tickGap
    /// A habit's day cell: this tall always, and this wide too wherever the
    /// period is short enough for the row to hold one per day at that size.
    /// A month keeps the height and gives up the width.
    static let habitCellSize: CGFloat = 20
    /// What a habit's name keeps before its cells give up any width.
    static let habitNameWidth: CGFloat = 120
    /// Between a section's heading and what it heads.
    static let headingGap: CGFloat = 14
    /// The air either side of the rule between two sections.
    static let sectionRuleGap: CGFloat = 26
    /// Between the two value columns.
    static let valueGap: CGFloat = 12
    static let statRowGap: CGFloat = 12
    /// Between a day's label and its timeline.
    static let dayLabelGap: CGFloat = 14
    static let dayRowGap: CGFloat = 9
    /// The extra air a month puts in front of each Monday, so a wall of day
    /// rows reads as weeks instead of one column of thirty.
    static let weekBreakGap: CGFloat = 12
    static let habitRowGap: CGFloat = 8
    /// Between the word chips under the day rows.
    static let chipGap: CGFloat = 8
    /// Between a year's two streak figures.
    static let columnGap: CGFloat = 56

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
    /// Between the table's rows.
    static let tableRowGap: CGFloat = 8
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

    /// Between a habit's day cells across. A week holds its seven as far
    /// apart as the rows are held apart down the block, so the cells read as
    /// an even field; a month has thirty-one to fit and closes them up.
    func habitCellGap(days: Int) -> CGFloat {
        days <= 7 ? Self.habitRowGap : Self.cellGap
    }

    /// How wide one habit day cell draws over a period of `days`: the square
    /// it wants, narrowed — never shortened — where a longer period cannot
    /// hold that many of them.
    func habitCellWidth(days: Int, streakWidth: CGFloat) -> CGFloat {
        let gaps = CGFloat(max(0, days - 1)) * habitCellGap(days: days)
        let forCells = contentWidth - Self.habitNameWidth - streakWidth - Self.valueGap - gaps
        return max(2, min(Self.habitCellSize, forCells / CGFloat(max(1, days))))
    }

    /// A habit's cells and the gaps between them.
    func gridWidth(days: Int, cellWidth: CGFloat) -> CGFloat {
        CGFloat(days) * cellWidth + CGFloat(max(0, days - 1)) * habitCellGap(days: days)
    }

    /// The width every streak chip in the block takes: the widest figure
    /// among them, so a two-digit run grows the whole column rather than one
    /// row of it, and every figure sits centred in the same box. Measured the
    /// way the Day page measures its own streak chips.
    static func streakWidth(streaks: [Int]) -> CGFloat {
        let digits = streaks.map { "\($0)".count }.max() ?? 1
        return max(streakMinWidth,
                   CGFloat(digits) * DayLayout.streakDigitWidth + DayLayout.streakChipPad)
    }
}

/// One period's body, in named sections divided by a rule: Overall — the
/// sleep and habit totals; Habits — every habit's run of days; Sessions —
/// what each type averaged and came to; Sessions by Day — the days as
/// full-day timelines on a shared 24-hour axis; and Themes — the words the
/// period came in for. The header bar above it carries the date range.
/// Shared by the Week, Month and Year pages, which differ only in the `kind`
/// they pass.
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
            section("Overall") { statBlock(stats) }

            if !stats.habits.isEmpty {
                sectionRule
                habitSection(stats)
            }

            let types = PeriodSummary.typeStats(
                period: period, statsByDay: statsByDay,
                averageOver: layout.averageUnitDays(periodDays: period.days.count), today: now
            )
            if !types.isEmpty {
                sectionRule
                sessionSection(types)
            }

            // Never on a year: its typical day says what 365 rows of them
            // would.
            if kind != .year {
                sectionRule
                section("Sessions by Day") { dayRows }
            }

            let mentions = PeriodSummary.mentions(period: period, statsByDay: statsByDay,
                                                  sleepStore: state.sleepStore)
            if !mentions.isEmpty {
                sectionRule
                section("Themes") { mentionChips(mentions) }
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

    // MARK: - Sections

    /// One named block of the card: what it is, then what it holds. Every
    /// section is titled, so a card reads as a list of answers rather than a
    /// wall of figures.
    private func section<Content: View>(
        _ title: String, @ViewBuilder content: () -> Content
    ) -> some View {
        section(title, trailing: { EmptyView() }, content: content)
    }

    /// A section whose columns need naming too — the weekday letters over a
    /// habit's cells, the two figures a session is measured by. They sit on
    /// the heading's own line, over the columns they name.
    private func section<Trailing: View, Content: View>(
        _ title: String,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: PeriodLayout.headingGap) {
            HStack(spacing: PeriodLayout.valueGap) {
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .fixedSize()
                Spacer(minLength: 8)
                trailing()
            }
            content()
        }
        .frame(width: layout.contentWidth, alignment: .leading)
    }

    /// The rule between two sections, with its own air either side.
    private var sectionRule: some View {
        Rectangle()
            .fill(Theme.divider)
            .frame(width: layout.contentWidth, height: 1)
            .padding(.vertical, PeriodLayout.sectionRuleGap)
    }

    // MARK: - Stat rows

    /// Sleep and Habits, one under the other, their figures landing in the
    /// same columns.
    private func statBlock(_ stats: PeriodStats) -> some View {
        VStack(alignment: .leading, spacing: PeriodLayout.statRowGap) {
            sleepRow(stats)
            if stats.habitCount > 0 {
                habitsRow(stats)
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

    /// Every habit the period was tracking, one to a row: the habit on the
    /// left, its days as cells, and the streak it stands at closing the row
    /// on the same edge the totals above end on. A week names the columns
    /// with the weekday letters over them.
    @ViewBuilder
    private func habitSection(_ stats: PeriodStats) -> some View {
        let habits = state.habitStore.enabledHabits
        let byId = Dictionary(uniqueKeysWithValues: stats.habits.map { ($0.id, $0) })
        if kind == .year {
            // A year of cells would be a third of a point each, so its
            // habits are bars and there are no columns to name.
            section("Habits") {
                VStack(alignment: .leading, spacing: PeriodLayout.habitBlockGap) {
                    ForEach(habits) { habit in
                        if let stat = byId[habit.id] {
                            habitBar(habit, stat: stat)
                        }
                    }
                }
            }
        } else {
            let days = stats.habits.first?.days.count ?? period.days.count
            // Measured once for the whole block: every chip takes the widest
            // figure's width, and the cells take what that leaves.
            let streakWidth = PeriodLayout.streakWidth(
                streaks: habits.compactMap { byId[$0.id]?.streak }
            )
            let cellWidth = layout.habitCellWidth(days: days, streakWidth: streakWidth)
            section("Habits") {
                weekdayHeader(days: days, cellWidth: cellWidth, streakWidth: streakWidth)
            } content: {
                VStack(alignment: .leading, spacing: PeriodLayout.habitRowGap) {
                    ForEach(habits) { habit in
                        if let stat = byId[habit.id] {
                            habitRow(habit, stat: stat,
                                     cellWidth: cellWidth, streakWidth: streakWidth)
                        }
                    }
                }
            }
        }
    }

    /// The weekday letters over a week's habit cells, one to a column and
    /// stopping where the cells do — the streak chips at the end of each row
    /// are not a day and go unnamed. Only a week: a month of columns would be
    /// thirty letters saying which weekday each was, which is what its own
    /// day rows below already say.
    @ViewBuilder
    private func weekdayHeader(days: Int, cellWidth: CGFloat, streakWidth: CGFloat) -> some View {
        if kind == .week, period.days.count == days {
            HStack(spacing: 0) {
                HStack(spacing: layout.habitCellGap(days: days)) {
                    ForEach(period.days) { day in
                        Text(day.weekdayLetter)
                            .font(.system(size: 13))
                            .foregroundStyle(day.isToday ? Theme.textPrimary : Theme.textSecondary)
                            .lineLimit(1)
                            .frame(width: cellWidth)
                    }
                }
                // The column each row ends with, held open so the letters
                // land over the cells rather than over the streaks.
                Spacer()
                    .frame(width: streakWidth + PeriodLayout.valueGap)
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
    private func habitRow(_ habit: Habit, stat: PeriodHabitStat,
                          cellWidth: CGFloat, streakWidth: CGFloat) -> some View {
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
            dayCells(habit, stat: stat, cellWidth: cellWidth)
                .frame(width: layout.gridWidth(days: stat.days.count, cellWidth: cellWidth),
                       alignment: .trailing)
            Text("\(stat.streak)")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(stat.streak > 0 ? Theme.onFill : Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // The block's own width, centred: every chip is the size of
                // the longest run among them, and as tall as the day cells
                // beside it.
                .frame(width: streakWidth, height: PeriodLayout.habitCellSize)
                .background(stat.streak > 0 ? habit.color : Theme.cellEmpty)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                .padding(.leading, PeriodLayout.valueGap)
        }
    }

    /// A habit's days, in the order the rows below them run: the habit's
    /// colour where it was kept, an empty cell where it wasn't. Every day is
    /// its own cell — a run of them used to be bridged into one bar, which
    /// read as a streak rather than as the days it was made of, and left the
    /// weekday letters over the seams instead of over the days. A week's
    /// cells are squares; a month's are the same height and as wide as thirty
    /// of them fit. The days the period hasn't reached yet are empty like any
    /// other day it wasn't kept.
    private func dayCells(_ habit: Habit, stat: PeriodHabitStat, cellWidth: CGFloat) -> some View {
        HStack(spacing: layout.habitCellGap(days: stat.days.count)) {
            ForEach(Array(stat.days.enumerated()), id: \.offset) { _, done in
                RoundedRectangle(cornerRadius: min(Theme.radius, cellWidth / 2))
                    .fill(done ? habit.color : Theme.cellEmpty)
                    .frame(width: cellWidth, height: PeriodLayout.habitCellSize)
            }
        }
    }

    // MARK: - Sessions

    /// Every session type the period held any of, with what it averaged and
    /// what it came to. Each column is drawn against its own biggest figure,
    /// so the bars rank the types against each other; against a fixed budget
    /// — a full eight-hour day of one thing — every real figure came out at
    /// the same sliver, which said nothing.
    private func sessionSection(_ types: [PeriodTypeStat]) -> some View {
        let width = layout.barColumnWidth
        return section("Sessions") {
            HStack(spacing: PeriodLayout.valueGap) {
                columnHeading(layout.averageColumnLabel, width: width)
                columnHeading("Total hrs", width: width)
            }
        } content: {
            sessionRows(types, width: width)
        }
    }

    private func sessionRows(_ types: [PeriodTypeStat], width: CGFloat) -> some View {
        let averageMax = Double(types.map(\.averageMinutes).max() ?? 0)
        let totalMax = Double(types.map(\.totalMinutes).max() ?? 0)
        return VStack(alignment: .leading, spacing: PeriodLayout.tableRowGap) {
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

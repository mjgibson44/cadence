import SwiftUI

/// Which page a summary card is drawn for: the last ten days, the last
/// thirty, or everything on record.
///
/// The two fixed windows are the same card at two lengths. The All page is
/// the one that differs: its window grows without limit, so anything drawn
/// once per day — the day rows, a habit's cells — is dropped rather than
/// squeezed, and each habit reports three figures instead.
enum PeriodKind {
    case tenDay, thirtyDay, allTime

    /// Ten rows read straight down; thirty are broken into weeks so a wall of
    /// day rows doesn't read as one long column.
    var breaksIntoWeeks: Bool { self == .thirtyDay }

    /// Whether the card draws anything with one mark per day. The All page
    /// never does: a window of a few hundred days draws cells a fraction of a
    /// point wide and a list of rows nobody can read down.
    var drawsPerDay: Bool { self != .allTime }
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
    /// A habit's day cell: this tall always, and this wide too wherever the
    /// period is short enough for the row to hold one per day at that size.
    /// A longer one keeps the height and gives up the width.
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
    /// The extra air the longer windows put in front of each Monday, so a wall
    /// of day rows reads as weeks instead of one column of thirty.
    static let weekBreakGap: CGFloat = 12
    static let habitRowGap: CGFloat = 8

    var contentWidth: CGFloat {
        DaySummaryLayout.contentWidth(pageWidth: pageWidth)
    }

    /// The day label column. Every window is a rolling one now, so its days
    /// carry dates rather than the weekday letters a Monday-to-Sunday week
    /// could get away with.
    static let dayLabelWidth: CGFloat = 38

    /// The session table's two value columns.
    static let barColumnMax: CGFloat = 240
    static let barColumnMin: CGFloat = 90
    /// What a session type's name keeps before the bars take the rest.
    static let typeNameWidth: CGFloat = 150
    /// Between the table's rows.
    static let tableRowGap: CGFloat = 8
    /// The figure sits in this much room at the right end of its bar.
    static let barFigureWidth: CGFloat = 52

    /// One of the All page's two streak columns. The floor is what "Longest"
    /// needs to sit in without touching the heading beside it — narrower and
    /// the two column names run together into one word on a phone.
    var habitStreakColumnWidth: CGFloat {
        min(76, max(68, (contentWidth - Self.habitNameWidth) / 4))
    }

    /// The All page's "Kept" column, which draws a bar rather than a figure:
    /// whatever the name and the two streak columns leave, between the same
    /// bounds the session table's bars keep.
    var habitKeptBarWidth: CGFloat {
        min(Self.barColumnMax,
            max(Self.barColumnMin,
                contentWidth - Self.habitNameWidth - 2 * habitStreakColumnWidth))
    }

    /// One of the table's two value columns.
    var barColumnWidth: CGFloat {
        min(Self.barColumnMax,
            max(Self.barColumnMin, (contentWidth - Self.typeNameWidth - Self.valueGap) / 2))
    }

    /// How many days one column of the table averages over: a day over ten
    /// days, a week over thirty, a month over everything.
    var averageUnitDays: Double {
        switch kind {
        case .tenDay: 1
        case .thirtyDay: 7
        case .allTime: 365.0 / 12
        }
    }

    /// What that column is called.
    var averageColumnLabel: String {
        switch kind {
        case .tenDay: "Daily avg"
        case .thirtyDay: "Weekly avg"
        case .allTime: "Monthly avg"
        }
    }

    /// What's left for a day's timeline after its label.
    var timelineWidth: CGFloat {
        max(60, contentWidth - Self.dayLabelWidth - Self.dayLabelGap)
    }

    /// How one habit's day cells are sized and spaced over a period of
    /// `days`: the square they want, held as far apart across as the rows are
    /// held apart down the block, so the block reads as one even field rather
    /// than as rows of dashes.
    ///
    /// A longer period pays for that spacing out of the cells' width — they
    /// narrow, never shorten. Only once a cell would be thinner than the gap
    /// beside it does the gap give way too and the two share what is left:
    /// past that point the air outweighs the marks and the row stops reading
    /// as a run of days at all.
    func habitCells(days: Int, streakWidth: CGFloat) -> (width: CGFloat, gap: CGFloat) {
        let count = CGFloat(max(1, days))
        let available = contentWidth - Self.habitNameWidth - streakWidth - Self.valueGap
        let roomy = (available - (count - 1) * Self.habitRowGap) / count
        guard roomy < Self.habitRowGap else {
            return (min(Self.habitCellSize, roomy), Self.habitRowGap)
        }
        let even = max(2, available / (2 * count - 1))
        return (even, even)
    }

    /// A habit's cells and the gaps between them.
    func gridWidth(days: Int, cells: (width: CGFloat, gap: CGFloat)) -> CGFloat {
        CGFloat(days) * cells.width + CGFloat(max(0, days - 1)) * cells.gap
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
/// period came in for. Shared by the 10d, 30d and All pages, which differ
/// only in the `kind` they pass.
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
            // The pages carry no date bar, so the card says for itself which
            // stretch of days it is reporting on.
            Text(period.label)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .padding(.bottom, PeriodLayout.headingGap)
            section("Overall") { statBlock(stats) }

            if !stats.habits.isEmpty {
                sectionRule
                habitSection(stats)
            }

            let types = PeriodSummary.typeStats(
                period: period, statsByDay: statsByDay,
                averageOver: layout.averageUnitDays, today: now
            )
            if !types.isEmpty {
                sectionRule
                sessionSection(types)
            }

            // Never on the All page: the table above says what an unbounded
            // list of day rows would.
            if kind.drawsPerDay {
                sectionRule
                section("Sessions by Day") { dayRows }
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

    /// A section whose columns need naming too — the two figures a session is
    /// measured by. They sit on the heading's own line, over the columns they
    /// name.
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

    /// Every habit the period was tracking, one to a row.
    ///
    /// The fixed windows draw the days themselves — a cell per day, and the
    /// streak closing the row on the same edge the totals above end on. The
    /// All page can't: its window grows without limit, so it reports each
    /// habit as three figures instead — how much of the stretch it was kept,
    /// where the run stands now, and the best run it ever managed.
    @ViewBuilder
    private func habitSection(_ stats: PeriodStats) -> some View {
        let habits = state.habitStore.enabledHabits
        let byId = Dictionary(uniqueKeysWithValues: stats.habits.map { ($0.id, $0) })
        if kind.drawsPerDay {
            let days = stats.habits.first?.days.count ?? period.days.count
            // Measured once for the whole block: every chip takes the widest
            // figure's width, and the cells take what that leaves.
            let streakWidth = PeriodLayout.streakWidth(
                streaks: habits.compactMap { byId[$0.id]?.streak }
            )
            let cells = layout.habitCells(days: days, streakWidth: streakWidth)
            section("Habits") {
                VStack(alignment: .leading, spacing: PeriodLayout.habitRowGap) {
                    ForEach(habits) { habit in
                        if let stat = byId[habit.id] {
                            habitRow(habit, stat: stat,
                                     cells: cells, streakWidth: streakWidth)
                        }
                    }
                }
            }
        } else {
            let bar = layout.habitKeptBarWidth
            let streak = layout.habitStreakColumnWidth
            section("Habits") {
                HStack(spacing: 0) {
                    // The bar's own heading sits at its left edge, the way
                    // the session table names its bars; the chip columns are
                    // named over the chips, which sit at their right.
                    habitColumnHeading("Kept", width: bar, alignment: .leading)
                    habitColumnHeading("Current", width: streak, alignment: .trailing)
                    habitColumnHeading("Longest", width: streak, alignment: .trailing)
                }
            } content: {
                VStack(alignment: .leading, spacing: PeriodLayout.habitRowGap) {
                    ForEach(habits) { habit in
                        if let stat = byId[habit.id] {
                            habitStatRow(habit, stat: stat, bar: bar, streak: streak)
                        }
                    }
                }
            }
        }
    }

    /// One habit on the All page: the habit, how much of the stretch it was
    /// kept as a bar, then the run it stands at and the best it managed.
    ///
    /// The share is a bar rather than a third chip — it is a proportion, and
    /// three chips in a row read as three streaks. A bar also says at a glance
    /// what a column of percentages makes you compare digit by digit.
    private func habitStatRow(_ habit: Habit, stat: PeriodHabitStat,
                              bar: CGFloat, streak: CGFloat) -> some View {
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
            percentBar(stat.percentKept, color: habit.color, width: bar)
            streakChip(stat.streak, color: habit.color)
                .frame(width: streak, alignment: .trailing)
            streakChip(stat.longest, color: habit.color)
                .frame(width: streak, alignment: .trailing)
        }
    }

    /// A habit's share of the stretch as a bar, with the figure at its
    /// right-hand end — the same shape the session table's bars take, so the
    /// card's two tables read the same way. The figure turns dark on the fill
    /// once a long bar reaches it.
    private func percentBar(_ percent: Int, color: Color, width: CGFloat) -> some View {
        let fill = width * CGFloat(min(100, max(0, percent))) / 100
        let reachesFigure = fill > width - PeriodLayout.barFigureWidth
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: Theme.radius)
                .fill(Theme.cellEmpty)
            if fill > 0 {
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(color)
                    .frame(width: fill)
            }
            Text("\(percent)%")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(percent == 0 ? Theme.textSecondary
                                 : (reachesFigure ? Theme.onFill : Theme.textPrimary))
                .lineLimit(1)
                .frame(width: width - 20, alignment: .trailing)
                .padding(.horizontal, 10)
        }
        .frame(width: width, height: DaySummaryLayout.cellHeight)
    }

    /// Names one of the All page's habit columns, over what it names.
    private func habitColumnHeading(_ label: String, width: CGFloat,
                                    alignment: Alignment) -> some View {
        Text(label)
            .font(.system(size: 15))
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
            .frame(width: width, alignment: alignment)
    }

    /// A streak in the habit's colour, dim at zero — the same chip the Habit
    /// page and the shorter cards close their habit rows with.
    private func streakChip(_ value: Int, color: Color) -> some View {
        Text("\(value)")
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(value > 0 ? Theme.onFill : Theme.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 8)
            .frame(minWidth: PeriodLayout.streakMinWidth,
                   minHeight: PeriodLayout.habitCellSize)
            .background(value > 0 ? color : Theme.cellEmpty)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }

    /// One habit's period: the habit itself on the left, then its days as
    /// cells — filled in the habit's colour on the days it was kept — then
    /// the streak it stood at, in its colour, dim at zero, like the Habit
    /// page's streak row, closing the row.
    private func habitRow(_ habit: Habit, stat: PeriodHabitStat,
                          cells: (width: CGFloat, gap: CGFloat),
                          streakWidth: CGFloat) -> some View {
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
            dayCells(habit, stat: stat, cells: cells)
                .frame(width: layout.gridWidth(days: stat.days.count, cells: cells),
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
    /// read as a streak rather than as the days it was made of. A ten-day
    /// window's cells are squares; a thirty-day window's keep the height and
    /// the spacing and give up the width.
    private func dayCells(_ habit: Habit, stat: PeriodHabitStat,
                          cells: (width: CGFloat, gap: CGFloat)) -> some View {
        HStack(spacing: cells.gap) {
            ForEach(Array(stat.days.enumerated()), id: \.offset) { _, done in
                RoundedRectangle(cornerRadius: min(Theme.radius, cells.width / 2))
                    .fill(done ? habit.color : Theme.cellEmpty)
                    .frame(width: cells.width, height: PeriodLayout.habitCellSize)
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
    /// timelines. The longer windows put extra air in front of each Monday, so
    /// the stack reads as weeks.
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
                .frame(width: PeriodLayout.dayLabelWidth, alignment: .leading)
            DayBlocksTimeline(
                blockColors: DaySummary.blockColors(state: state, dayKey: day.key,
                                                    stats: statsByDay[day.key],
                                                    isToday: day.isToday, now: now),
                width: layout.timelineWidth,
                nowMinutes: day.isToday ? TimeFormatting.minutesFromMidnight(of: now) : nil
            )
        }
    }

    /// The date a row is for, and the weekday it fell on. Every window rolls
    /// rather than aligning to a calendar week, so the weekday letter alone
    /// would say nothing about which day is which.
    private func dayLabel(_ day: DayRow) -> some View {
        HStack(spacing: 6) {
            Text("\(day.dayNumber)")
                .font(.system(size: 14, weight: day.isToday ? .bold : .regular))
                .foregroundStyle(day.isToday ? Theme.textPrimary : Theme.textSecondary)
                // Left in its column, so the 1st sits on the same edge as the
                // 31st; the fixed width keeps the weekday letters lined up
                // behind it either way.
                .frame(width: 18, alignment: .leading)
            Text(day.weekdayLetter)
                .font(.system(size: 14))
                .foregroundStyle(day.isToday ? Theme.textSecondary : Theme.textTertiary)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

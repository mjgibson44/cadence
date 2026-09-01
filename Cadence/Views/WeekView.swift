import SwiftUI

/// Shared geometry for the week cards, matched to the Day page's column so
/// the two pages read as one system.
enum WeekLayout {
    static let maxContentWidth = DaySummaryLayout.maxContentWidth
    /// Air above and below a card's content, the same as a day's.
    static let edgePad = DaySummaryLayout.dayEdgePad
    /// Every line in a card ends in a pair of value columns pinned to the
    /// right of its block: the sleep and habit totals above, each habit's
    /// streak and days below. Sized per row kind — the stat values carry
    /// their unit word and the habit figures don't — so each pair reads as a
    /// pair while both end on the same edge.
    static let totalColumnWidth: CGFloat = 118
    static let avgColumnWidth: CGFloat = 100
    static let streakColumnWidth: CGFloat = 46
    static let weekFractionWidth: CGFloat = 34
    /// Between the two value columns.
    static let valueGap: CGFloat = 12
    static let statRowGap: CGFloat = 12
    /// The date-range line, and the air under it before the stats — together
    /// with the card's top padding this is the sticky header's fixed height,
    /// which the sticky math needs rather than having to measure.
    static let headerRowHeight: CGFloat = 22
    static let headerBottomPad: CGFloat = 14
    static var headerHeight: CGFloat { edgePad + headerRowHeight + headerBottomPad }
    /// The weekday letter column beside each day's timeline.
    static let dayLabelWidth: CGFloat = 18
    static let dayLabelGap: CGFloat = 14
    static let dayRowGap: CGFloat = 5
    /// Between the stats block and the seven day rows.
    static let sectionGap: CGFloat = 22
    static let habitRowGap: CGFloat = 8
    /// Between the word chips under the day rows.
    static let chipGap: CGFloat = 8
    /// Between the card's two columns, when it has room for two.
    static let columnGap: CGFloat = 56
    /// What one column needs for a label and both value columns; under it the
    /// card runs everything down a single column instead.
    static let minColumnWidth: CGFloat = 290

    static func contentWidth(pageWidth: CGFloat) -> CGFloat {
        DaySummaryLayout.contentWidth(pageWidth: pageWidth)
    }

    /// What's left for a day's timeline after its weekday letter.
    static func timelineWidth(pageWidth: CGFloat) -> CGFloat {
        max(60, contentWidth(pageWidth: pageWidth) - dayLabelWidth - dayLabelGap)
    }

    /// One column system for the whole card: Sleep and Habits sit in the same
    /// two columns the habits below them do, so every line's values land on
    /// the same edges.
    static func columns(pageWidth: CGFloat) -> Int {
        let width = contentWidth(pageWidth: pageWidth)
        return (width - columnGap) / 2 >= minColumnWidth ? 2 : 1
    }

    static func columnWidth(pageWidth: CGFloat) -> CGFloat {
        let width = contentWidth(pageWidth: pageWidth)
        return columns(pageWidth: pageWidth) == 2 ? (width - columnGap) / 2 : width
    }
}

/// The Week page: one card per Monday-to-Sunday week, oldest first, with this
/// week at the bottom and scrolled into view. Each card sums the week — its
/// sleep, its habits, the habits kept every day — over the seven day
/// timelines it's made of. Scrolling back into past weeks surfaces a "Back to
/// this week" button.
struct WeekView: View {
    @Bindable var state: AppState
    /// Whether the page is scrolled away from this week (the bottom). A flip
    /// rather than a distance, so scrolling doesn't re-render every frame.
    @State private var isAwayFromThisWeek = false

    static let scrollSpace = "weekScroll"

    var body: some View {
        let rows = WeekRows.rows(from: earliestDataDate)

        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView {
                    // Periodic so today's row on this week's card creeps
                    // forward without any interaction.
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        WeekList(
                            state: state, rows: rows, pageWidth: geo.size.width, now: context.date,
                            viewportHeight: geo.size.height,
                            onCurrentWeekVisibilityChange: { isAwayFromThisWeek = !$0 }
                        )
                    }
                }
                .coordinateSpace(name: Self.scrollSpace)
                .onAppear {
                    // A layout turn later, so the target card includes its
                    // rows before it's aligned.
                    DispatchQueue.main.async {
                        if let current = rows.last(where: \.isCurrent) {
                            proxy.scrollTo(current.key, anchor: .bottom)
                        }
                    }
                }
                .overlay(alignment: .bottom) {
                    if isAwayFromThisWeek, let current = rows.last(where: \.isCurrent) {
                        ScrollBackButton(label: "Back to this week") {
                            withAnimation(.easeInOut(duration: 0.35)) {
                                proxy.scrollTo(current.key, anchor: .bottom)
                            }
                        }
                    }
                }
            }
            .frame(width: geo.size.width, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The oldest day with anything on it, so the list starts where the data
    /// does. Habits count here as well as sessions and sleep — a week card is
    /// as much about them.
    private var earliestDataDate: Date? {
        let earliestSession = state.statsStore.allDays
            .filter { !$0.sessionLog.isEmpty }
            .compactMap { DayRows.date(for: $0.date) }
            .min()
        return [earliestSession, state.sleepStore.earliestDate,
                state.habitStore.earliestCompletionDate].compactMap(\.self).min()
    }
}

/// The week cards — kept ScrollView-free so snapshots can render it.
struct WeekList: View {
    let state: AppState
    let rows: [WeekRow]
    let pageWidth: CGFloat
    var now: Date = Date()
    /// The scroll viewport's height, for judging what's on screen. Snapshot
    /// renders have no scroll space to measure against.
    var viewportHeight: CGFloat = 0
    /// Snapshot renders have no scroll space to measure against.
    var stickyHeaders: Bool = true
    /// Fires with whether any part of this week's card is currently visible.
    var onCurrentWeekVisibilityChange: ((Bool) -> Void)? = nil

    var body: some View {
        let statsByDay = Dictionary(uniqueKeysWithValues: state.statsStore.allDays.map { ($0.date, $0) })
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                StickySection(
                    coordinateSpace: WeekView.scrollSpace,
                    isSticky: stickyHeaders,
                    headerHeight: WeekLayout.headerHeight
                ) {
                    WeekCardHeader(week: row, pageWidth: pageWidth)
                } content: {
                    WeekCard(state: state, week: row, statsByDay: statsByDay,
                             pageWidth: pageWidth, now: now)
                    Rectangle().fill(Theme.divider).frame(height: 1)
                }
                .id(row.key)
                .background {
                    if row.isCurrent { currentWeekVisibilityTracker }
                }
            }
        }
    }

    /// This week's card measured against the viewport, so the "Back to this
    /// week" button only appears once the whole card has scrolled off — not
    /// merely once it stops being centered.
    @ViewBuilder
    private var currentWeekVisibilityTracker: some View {
        if let onCurrentWeekVisibilityChange {
            GeometryReader { geo in
                let isVisible = DayList.isOnScreen(
                    frame: geo.frame(in: .named(WeekView.scrollSpace)),
                    viewportHeight: viewportHeight
                )
                Color.clear
                    .onChange(of: isVisible, initial: true) { _, new in
                        onCurrentWeekVisibilityChange(new)
                    }
            }
        }
    }
}

/// A week's header — the piece that stays fixed at the top of the scroll area
/// while the week's rows slide under it, so the reader always knows which week
/// they're looking at (opaque for exactly that reason). The date range leads;
/// the week still being lived says so in the opposite corner.
struct WeekCardHeader: View {
    let week: WeekRow
    let pageWidth: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(week.label)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .scalableTitle()
                // The date range gets its width first; the note yields.
                .layoutPriority(1)
            Spacer(minLength: 8)
            if week.isCurrent {
                Text("Data will be complete Sunday at Midnight")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textTertiary)
                    // One line, shrinking on a narrow window: the header's
                    // height is fixed, so a second line has nowhere to go.
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .frame(height: WeekLayout.headerRowHeight)
        .frame(width: WeekLayout.contentWidth(pageWidth: pageWidth), alignment: .leading)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        // The air above matches a day card's; the air below is the gap to the
        // stats. Together with the line they add up to `headerHeight`, so the
        // fixed frame only pins the height the sticky math assumes — it
        // doesn't recentre the line inside it.
        .padding(.top, WeekLayout.edgePad)
        .padding(.bottom, WeekLayout.headerBottomPad)
        .frame(height: WeekLayout.headerHeight)
        .background(Theme.background)
    }
}

/// One week's body: the sleep and habit totals, every habit's week, the seven
/// days as full-day timelines on the same 24-hour axis the Day page uses, and
/// the words the week came in for. Sits under a `WeekCardHeader`, which
/// carries the date range.
struct WeekCard: View {
    let state: AppState
    let week: WeekRow
    /// dayKey → that day's stats, built once for the whole list.
    let statsByDay: [String: DailyStats]
    let pageWidth: CGFloat
    var now: Date = Date()

    var body: some View {
        let stats = WeekSummary.stats(week: week, habitStore: state.habitStore,
                                      sleepStore: state.sleepStore, today: now)
        VStack(alignment: .leading, spacing: 0) {
            statBlock(stats)

            if !stats.habits.isEmpty {
                habitGrid(stats)
                    .padding(.top, WeekLayout.sectionGap)
            }

            VStack(alignment: .leading, spacing: WeekLayout.dayRowGap) {
                ForEach(week.days) { day in
                    dayRow(day)
                }
            }
            .padding(.top, WeekLayout.sectionGap)

            let mentions = WeekSummary.mentions(week: week, statsByDay: statsByDay,
                                                sleepStore: state.sleepStore)
            if !mentions.isEmpty {
                mentionChips(mentions)
                    .padding(.top, WeekLayout.sectionGap)
            }
        }
        // Pinned to the column rather than sized by its children: a long
        // label or an unwrapped sentence would otherwise widen the card, and
        // every card on the page would centre itself against it.
        .frame(width: WeekLayout.contentWidth(pageWidth: pageWidth), alignment: .leading)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        // The header carries the air above; this is the matching air below.
        .padding(.bottom, WeekLayout.edgePad)
    }

    // MARK: - Stat rows

    /// Sleep and Habits: side by side in the card's two columns when the
    /// window has room for them, stacked when it doesn't.
    @ViewBuilder
    private func statBlock(_ stats: WeekStats) -> some View {
        let width = WeekLayout.columnWidth(pageWidth: pageWidth)
        if WeekLayout.columns(pageWidth: pageWidth) == 2, stats.habitCount > 0 {
            HStack(alignment: .top, spacing: WeekLayout.columnGap) {
                sleepRow(stats).frame(width: width, alignment: .leading)
                habitsRow(stats).frame(width: width, alignment: .leading)
                Spacer(minLength: 0)
            }
        } else {
            VStack(alignment: .leading, spacing: WeekLayout.statRowGap) {
                sleepRow(stats).frame(width: width, alignment: .leading)
                if stats.habitCount > 0 {
                    habitsRow(stats).frame(width: width, alignment: .leading)
                }
            }
        }
    }

    private func sleepRow(_ stats: WeekStats) -> some View {
        statRow(label: "Sleep",
                total: stats.sleepNights == 0 ? "—"
                    : TimeFormatting.sleepHours(minutes: stats.totalSleepMinutes),
                average: stats.averageSleepMinutes.map(TimeFormatting.sleepHours) ?? "—")
    }

    private func habitsRow(_ stats: WeekStats) -> some View {
        statRow(label: "Habits",
                total: "\(stats.habitsCompleted)/\(stats.habitsPossible)",
                average: "\(WeekSummary.averageLabel(stats.averageHabits))/\(stats.habitCount)")
    }

    /// One stat line: its name on the left, then the two figures together at
    /// the right of the column — the same place a habit's streak and days sit.
    private func statRow(label: String, total: String, average: String) -> some View {
        HStack(spacing: 0) {
            Text(label)
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            statValue(total, unit: "Total")
                .frame(width: WeekLayout.totalColumnWidth, alignment: .trailing)
            statValue(average, unit: "Avg")
                .frame(width: WeekLayout.avgColumnWidth, alignment: .trailing)
                .padding(.leading, WeekLayout.valueGap)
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

    /// Every habit the week was tracking, laid out in the card's columns:
    /// the habit on the left, then its streak and the days it was kept,
    /// landing on the same edges as the totals above. Nothing labels the
    /// block — the fractions say what it is — and the habit kept all seven
    /// days marks itself by wearing its own colour on that fraction.
    private func habitGrid(_ stats: WeekStats) -> some View {
        let habits = state.habitStore.enabledHabits
        let byId = Dictionary(uniqueKeysWithValues: stats.habits.map { ($0.id, $0) })
        let columns = WeekLayout.columns(pageWidth: pageWidth)
        let width = WeekLayout.columnWidth(pageWidth: pageWidth)
        return VStack(alignment: .leading, spacing: WeekLayout.habitRowGap) {
            ForEach(Array(stride(from: 0, to: habits.count, by: columns)), id: \.self) { start in
                HStack(spacing: WeekLayout.columnGap) {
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

    /// One habit's week: the habit itself on the left, then the days it was
    /// kept, then the streak it stood at — in its colour, dim at zero, like
    /// the Habit page's streak row — closing the row.
    private func habitCell(_ habit: Habit, stat: WeekHabitStat) -> some View {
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
            Text("\(stat.completed)/7")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(stat.isSuper ? habit.color : Theme.textSecondary)
                .lineLimit(1)
                .fixedSize()
                .frame(width: WeekLayout.weekFractionWidth, alignment: .trailing)
            Text("\(stat.streak)")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(stat.streak > 0 ? Theme.onFill : Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 8)
                .frame(minWidth: 44, minHeight: 26)
                .background(stat.streak > 0 ? habit.color : Theme.cellEmpty)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                .frame(width: WeekLayout.streakColumnWidth, alignment: .trailing)
                .padding(.leading, WeekLayout.valueGap)
        }
    }

    // MARK: - What the week was said to be

    /// The words the week came in for, most-said first: the feelings and
    /// symptoms picked after sessions, what was eaten and how it sat, the
    /// nights' symptoms. Each chip carries its count and the colour of where
    /// it came from, so a heavy week reads at a glance without opening a
    /// single day.
    private func mentionChips(_ mentions: WeekMentions) -> some View {
        FlowLayout(spacing: WeekLayout.chipGap) {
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
        .frame(width: WeekLayout.contentWidth(pageWidth: pageWidth), alignment: .leading)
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

    /// A word wears the icon and colour of wherever it was said — the same
    /// pairs the day list uses for its rows.
    private static func icon(for kind: WeekMentionKind) -> String {
        switch kind {
        case .feeling: "heart"
        case .health: "exclamationmark.triangle"
        case .food: "drop"
        case .sleep: "moon"
        case .mood: "face.smiling"
        }
    }

    /// A step down from white: the chips are a footnote to the week, not a
    /// headline.
    private static let chipInk = Color.white.opacity(0.8)

    // MARK: - Day rows

    /// One day of the week: its weekday letter, then everything that happened
    /// on it, on the same 24-hour axis as the Day page's timelines.
    private func dayRow(_ day: DayRow) -> some View {
        HStack(spacing: WeekLayout.dayLabelGap) {
            Text(day.weekdayLetter)
                .font(.system(size: 15, weight: day.isToday ? .bold : .regular))
                .foregroundStyle(day.isToday ? Theme.textPrimary : Theme.textSecondary)
                .frame(width: WeekLayout.dayLabelWidth, alignment: .leading)
            DayBlocksTimeline(
                blockColors: DaySummary.header(state: state, dayKey: day.key,
                                               stats: statsByDay[day.key],
                                               isToday: day.isToday, now: now).blockColors,
                width: WeekLayout.timelineWidth(pageWidth: pageWidth)
            )
        }
    }
}

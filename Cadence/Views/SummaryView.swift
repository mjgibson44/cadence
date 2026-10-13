import SwiftUI

/// The stretches the Summary page can be set to: the last fourteen or
/// twenty-eight days, or a calendar week, month or year — the one being
/// lived, or any before it, stepped back to one at a time.
enum SummaryRange: String, CaseIterable, Identifiable {
    case fourteenDays = "14d"
    case twentyEightDays = "28d"
    case week = "Week"
    case month = "Month"
    case year = "Year"

    var id: String { rawValue }

    /// What one step back or forward moves by, for the calendar stretches.
    /// The rolling ones always end today, so they have nothing to step.
    var step: Calendar.Component? {
        switch self {
        case .fourteenDays, .twentyEightDays: nil
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }

    /// The stretch `offset` steps back from the one holding today — the last
    /// so-many days for the rolling stretches, whatever the offset — with
    /// every one of its days, the ones still to come included.
    func period(offset: Int, today now: Date = Date()) -> PeriodRow {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        switch self {
        case .fourteenDays:
            return TrailingRows.row(days: 14, today: now)
        case .twentyEightDays:
            return TrailingRows.row(days: 28, today: now)
        case .week:
            let start = calendar.date(byAdding: .weekOfYear, value: offset,
                                      to: DayKey.startOfWeek(containing: today))!
            let end = calendar.date(byAdding: .day, value: 6, to: start)!
            return PeriodRows.row(start: start, dayCount: 7,
                                  label: PeriodRows.rangeLabel(from: start, to: end, today: today),
                                  isCurrent: offset == 0, today: now)
        case .month:
            let anchor = calendar.date(byAdding: .month, value: offset,
                                       to: MonthRows.start(ofMonthContaining: today))!
            return MonthRows.row(containing: anchor, today: now)
        case .year:
            let thisYear = calendar.dateInterval(of: .year, for: today)!.start
            let start = calendar.date(byAdding: .year, value: offset, to: thisYear)!
            let dayCount = calendar.range(of: .day, in: .year, for: start)?.count ?? 365
            return PeriodRows.row(start: start, dayCount: dayCount,
                                  label: start.formatted(.dateTime.year()),
                                  isCurrent: offset == 0, today: now)
        }
    }

    /// A stretch cut off at today, for the figures: the days still to come
    /// have nothing in them, and counting them would only drag every share
    /// and average down. A stretch already over is returned as it is.
    static func elapsed(_ period: PeriodRow, today now: Date = Date()) -> PeriodRow {
        let today = Calendar.current.startOfDay(for: now)
        let count = period.days.filter { $0.date <= today }.count
        guard count > 0, count < period.days.count else { return period }
        return PeriodRows.row(start: period.start, dayCount: count, label: period.label,
                              isCurrent: period.isCurrent, today: now)
    }
}

/// The Summary page: a choice of stretch along the top — the last 14 or 28
/// days, or a week, a month or a year, stepped back through one at a time —
/// and for it, Overall's sleep and habit figures, a graph of the stretch's
/// sessions, habits or sleep, each habit's share and streaks, and what each
/// session type came to.
struct SummaryView: View {
    @Bindable var state: AppState
    @State private var range: SummaryRange = .twentyEightDays
    /// Steps back from the stretch holding today; never forward of it.
    @State private var offset = 0

    var body: some View {
        PeriodPage { size in
            ScrollView {
                // Periodic so today's figures creep forward without any
                // interaction — and so the stretch rolls over at midnight.
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    let full = range.period(offset: offset, today: context.date)
                    let lockedBefore = state.historyLockedBefore(now: context.date)
                    let isLocked = isLocked(full, lockedBefore: lockedBefore)
                    let width = DaySummaryLayout.contentWidth(pageWidth: size.width)
                    VStack(spacing: 0) {
                        controls(full)
                            .frame(width: width, alignment: .leading)
                            .padding(.top, 16)
                        if let lockedBefore, !isLocked, full.start < lockedBefore {
                            UnlockStrip(state: state, lockedBefore: lockedBefore)
                                .frame(width: width)
                                .padding(.top, 16)
                        }
                        PeriodCard(state: state, kind: .summary(range),
                                   period: SummaryRange.elapsed(full, today: context.date),
                                   statsByDay: SummaryView.statsByDay(state),
                                   pageWidth: size.width, now: context.date,
                                   chartPeriod: full, lockedBefore: lockedBefore)
                            .historyLock(isLocked, state: state, alignment: .top)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Every day's stats, today's live log among them: it lives on `today`
    /// until it saves, so it's read from there rather than from the history.
    static func statsByDay(_ state: AppState) -> [String: DailyStats] {
        var days = state.statsByDay
        days[state.statsStore.today.date] = state.statsStore.today
        return days
    }

    // MARK: - Controls

    private func controls(_ period: PeriodRow) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            rangePicker
            HStack(spacing: 4) {
                if range.step != nil {
                    stepButton("chevron.left", label: "Previous", enabled: canGoBack(period)) {
                        offset -= 1
                    }
                }
                Text(period.label)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(range.step != nil ? Theme.textPrimary : Theme.textSecondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .padding(.horizontal, range.step != nil ? 6 : 0)
                if range.step != nil {
                    stepButton("chevron.right", label: "Next", enabled: offset < 0) {
                        offset += 1
                    }
                }
            }
        }
    }

    /// The five stretches, as one row of capsules.
    private var rangePicker: some View {
        HStack(spacing: 6) {
            ForEach(SummaryRange.allCases) { option in
                Button {
                    range = option
                    offset = 0
                } label: {
                    Text(option.rawValue)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(range == option ? Theme.textPrimary : Theme.textSecondary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .frame(height: Theme.controlHeight)
                        .background(Capsule().fill(range == option ? Theme.controlHover : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(range == option ? .isSelected : [])
            }
        }
    }

    private func stepButton(_ symbol: String, label: String, enabled: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(enabled ? Theme.textPrimary : Theme.textTertiary)
                .frame(width: Theme.controlHeight, height: Theme.controlHeight)
                .background(Circle().fill(Theme.control))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    /// Wholly behind the unlock card: a stretch with none of its days in the
    /// free week, or a year that reaches back past it — a year's graph is a
    /// bar a week or a month, and one open week of it would say nothing.
    /// Anything else shows its open days and blurs the rest. See
    /// `HistoryWindow`.
    private func isLocked(_ period: PeriodRow, lockedBefore: Date?) -> Bool {
        guard let lockedBefore else { return false }
        if range == .year { return period.start < lockedBefore }
        return period.end < lockedBefore
    }

    /// Back as far as the stretch holding the first day anything was
    /// recorded, and no further.
    private func canGoBack(_ period: PeriodRow) -> Bool {
        guard let first = state.firstRecordedDay else { return false }
        return period.start > Calendar.current.startOfDay(for: first)
    }
}

/// The Sessions page: one card over the last so-many days,
/// ending today. There is nothing to step through and nothing to pick, so
/// the card says for itself which days it covers.
struct WindowSummaryView: View {
    @Bindable var state: AppState
    let kind: PeriodKind
    let days: Int

    var body: some View {
        PeriodPage { size in
            ScrollView {
                // Periodic so today's row creeps forward without any
                // interaction — and so the window rolls over at midnight.
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    let lockedBefore = state.historyLockedBefore(now: context.date)
                    VStack(spacing: 0) {
                        if let lockedBefore {
                            UnlockStrip(state: state, lockedBefore: lockedBefore)
                                .frame(width: DaySummaryLayout.contentWidth(pageWidth: size.width))
                                .padding(.top, 16)
                        }
                        PeriodCard(state: state, kind: kind,
                                   period: TrailingRows.row(days: days, today: context.date),
                                   statsByDay: SummaryView.statsByDay(state),
                                   pageWidth: size.width, now: context.date,
                                   lockedBefore: lockedBefore)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - The graph

/// The Summary page's graph, under Overall: the stretch's sessions, habits or
/// sleep, picked above it, as a bar a day — or across a year, a bar a week,
/// or a month where there isn't room for fifty-odd weeks — each the average
/// day or night of its week or month. Sessions stack in their types'
/// colours, habits in theirs.
struct SummaryChart: View {
    let state: AppState
    let range: SummaryRange
    /// The whole stretch, the days still to come included.
    let period: PeriodRow
    let statsByDay: [String: DailyStats]
    /// The room the graph has, which decides a year's weeks or months.
    let width: CGFloat
    let now: Date
    /// Bars before this are locked: a panel stands in for them.
    var lockedBefore: Date? = nil
    @State private var picked: Metric = .sessions

    private var metrics: [Metric] { Metric.available(state.preferences) }
    /// What was picked, or with its part switched off, the first graph left.
    private var metric: Metric { metrics.contains(picked) ? picked : (metrics.first ?? picked) }

    enum Metric: String, CaseIterable, Identifiable {
        case sessions = "Sessions"
        case habits = "Habits"
        case sleep = "Sleep"

        var id: String { rawValue }

        /// The graphs of the parts in use.
        static func available(_ preferences: PreferencesStore) -> [Metric] {
            allCases.filter {
                switch $0 {
                case .sessions: preferences.sessionsEnabled
                case .habits: preferences.habitsEnabled
                case .sleep: preferences.sleepEnabled
                }
            }
        }
    }

    /// The narrowest a year's week may draw before the graph falls back to
    /// months.
    static let minWeekSlot: CGFloat = 7

    var body: some View {
        let unit = bucketUnit
        let habits = state.habitStore.enabledHabits
        let buckets = Self.buckets(metric: metric, period: period, unit: unit, state: state,
                                   statsByDay: statsByDay, now: now)
        VStack(alignment: .leading, spacing: 14) {
            picker
            switch metric {
            case .sessions:
                StackedBarChart(
                    title: title("Hours logged a day"), buckets: buckets, unit: unit,
                    lockedBefore: lockedBefore,
                    axisLabel: { "\(PeriodSummary.averageLabel($0))h" },
                    caption: { caption($0, unit: unit, value: hours($0.total)) }
                )
            case .habits:
                StackedBarChart(
                    title: title("Habits kept a day"), buckets: buckets, unit: unit,
                    lockedBefore: lockedBefore,
                    ceiling: Double(max(1, habits.count)),
                    yTicks: ChartData.wholeTicks(max(1, habits.count)).map(Double.init),
                    axisLabel: { "\(Int($0))" },
                    caption: { caption($0, unit: unit,
                                       value: "\(PeriodSummary.averageLabel($0.total)) of \(habits.count)") }
                )
            case .sleep:
                StackedBarChart(
                    title: title("Hours slept a night"), buckets: buckets, unit: unit,
                    lockedBefore: lockedBefore,
                    axisLabel: { "\(PeriodSummary.averageLabel($0))h" },
                    caption: { caption($0, unit: unit, value: hours($0.total)) }
                )
            }
        }
    }

    /// A day a bar, except across a year: a week a bar where fifty-odd of
    /// them fit, a month where they don't.
    private var bucketUnit: Calendar.Component {
        guard range == .year else { return .day }
        return width / 53 >= Self.minWeekSlot ? .weekOfYear : .month
    }

    private func title(_ base: String) -> String {
        switch bucketUnit {
        case .weekOfYear: "\(base), week by week"
        case .month: "\(base), month by month"
        default: base
        }
    }

    private func hours(_ value: Double) -> String {
        TimeFormatting.durationLabel(minutes: Int((value * 60).rounded()))
    }

    /// The picked bar: when it was, and what it came to — an average, for a
    /// week's or a month's bar.
    private func caption(_ bucket: ChartBucket, unit: Calendar.Component, value: String) -> String {
        let date: String
        switch unit {
        case .weekOfYear: date = "Week of " + bucket.date.formatted(.dateTime.month(.abbreviated).day())
        case .month: date = bucket.date.formatted(.dateTime.month(.wide))
        default: date = bucket.date.formatted(.dateTime.month(.abbreviated).day())
        }
        return unit == .day ? "\(date) · \(value)" : "\(date) · \(value) avg"
    }

    /// Sessions, Habits or Sleep: one choice, lit.
    private var picker: some View {
        HStack(spacing: 6) {
            ForEach(metrics) { option in
                Button {
                    picked = option
                } label: {
                    Text(option.rawValue)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(metric == option ? Theme.textPrimary : Theme.textSecondary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .frame(height: Theme.controlHeight)
                        .background(Capsule().fill(metric == option ? Theme.controlHover : Theme.control))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(metric == option ? .isSelected : [])
            }
        }
    }

    /// The stretch's days gathered into bars of `unit` — a day each, or the
    /// week or month each falls in — every bar the average day of the days
    /// in it that have happened. A bar whose days are all still to come is
    /// kept, empty, so the axis runs the whole stretch.
    static func buckets(metric: Metric, period: PeriodRow, unit: Calendar.Component,
                        state: AppState, statsByDay: [String: DailyStats],
                        now: Date) -> [ChartBucket] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        var groups: [(start: Date, keys: [String])] = []
        for day in period.days {
            let start = unit == .day ? day.date
                : (calendar.dateInterval(of: unit, for: day.date)?.start ?? day.date)
            if groups.last?.start != start { groups.append((start: start, keys: [])) }
            if day.date <= today { groups[groups.count - 1].keys.append(day.key) }
        }
        let habits = state.habitStore.enabledHabits
        return groups.map { group in
            let segments: [ChartSegment]
            switch metric {
            case .sessions:
                segments = ChartData.sessionSegments(dayKeys: group.keys, statsByDay: statsByDay,
                                                     sessionTypeStore: state.sessionTypeStore)
            case .habits:
                segments = ChartData.habitSegments(habits: habits, habitStore: state.habitStore,
                                                   dayKeys: group.keys)
            case .sleep:
                segments = ChartData.sleepSegments(dayKeys: group.keys, sleepStore: state.sleepStore)
            }
            return ChartBucket(date: group.start, segments: segments)
        }
    }
}

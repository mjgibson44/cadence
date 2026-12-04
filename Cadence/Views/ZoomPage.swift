import SwiftUI

/// How far out the phone's one page is looking: a single day, the week it's
/// in, or its month. Every level is around `AppState.selectedDay`, so zooming
/// out and back in again lands on the same day.
enum CalendarZoom: Int, Comparable {
    case day, week, month

    static func < (a: CalendarZoom, b: CalendarZoom) -> Bool { a.rawValue < b.rawValue }

    /// The level above, which the bar's back button goes up to.
    var out: CalendarZoom? { CalendarZoom(rawValue: rawValue + 1) }
}

/// How the single page changes: zooming between levels, or sliding to the
/// next or previous day, week or month.
enum ZoomMotion {
    case zoom, forward, back
}

/// The stretches the single page shows, worked out from the selected day.
enum CalendarPeriods {
    static func today(_ now: Date = Date()) -> Date { Calendar.current.startOfDay(for: now) }

    /// The seven days, Monday first, of the week holding `day`.
    static func weekDays(_ day: Date) -> [Date] {
        let start = DayKey.startOfWeek(containing: day)
        return (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: start) }
    }

    /// The Day page's tabs: seven days ending today — or, paged back, the
    /// seven before those, and so on — holding the picked day, so today is
    /// always the rightmost tab rather than wherever its week puts it.
    static func stripDays(_ day: Date, now: Date = Date()) -> [Date] {
        let calendar = Calendar.current
        let today = today(now)
        let back = max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: today).day ?? 0)
        let end = calendar.date(byAdding: .day, value: -7 * (back / 7), to: today)!
        return (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: end) }
    }

    static func weekRow(_ day: Date, now: Date) -> PeriodRow {
        let calendar = Calendar.current
        let start = DayKey.startOfWeek(containing: day)
        let end = calendar.date(byAdding: .day, value: 6, to: start)!
        return PeriodRows.row(start: start, dayCount: 7,
                              label: PeriodRows.rangeLabel(from: start, to: end, today: now),
                              isCurrent: start <= today(now) && today(now) <= end, today: now)
    }

    static func monthRow(_ day: Date, now: Date) -> PeriodRow {
        MonthRows.row(containing: day, today: now)
    }

    /// The page's title at each level: "Wednesday, Dec 2", "Nov 30 – Dec 6",
    /// "December 2026".
    static func title(_ zoom: CalendarZoom, day: Date, now: Date = Date()) -> String {
        switch zoom {
        case .day:
            return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        case .week:
            return weekRow(day, now: now).label
        case .month:
            return day.formatted(.dateTime.month(.wide).year())
        }
    }

    /// What the level's back button is called: the level it goes up to.
    static func outLabel(_ zoom: CalendarZoom, day: Date) -> String {
        switch zoom {
        case .day: "Week"
        case .week: day.formatted(.dateTime.month(.wide))
        case .month: ""
        }
    }

    /// One step of the level — a day, a week or a month — back or forward.
    static func step(_ zoom: CalendarZoom, from day: Date, by count: Int) -> Date {
        let component: Calendar.Component = switch zoom {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        }
        return Calendar.current.date(byAdding: component, value: count, to: day) ?? day
    }

    /// The first day of the stretch the level shows around `day`.
    static func start(_ zoom: CalendarZoom, of day: Date) -> Date {
        switch zoom {
        case .day: Calendar.current.startOfDay(for: day)
        case .week: DayKey.startOfWeek(containing: day)
        case .month: MonthRows.start(ofMonthContaining: day)
        }
    }

    /// The day to pick when paging to the stretch starting `start`: the
    /// same place in it as the day picked before — the same weekday, the
    /// same date in the month — but never past today.
    static func day(_ zoom: CalendarZoom, in start: Date, keeping picked: Date) -> Date {
        let calendar = Calendar.current
        let offset = calendar.dateComponents([.day], from: Self.start(zoom, of: picked), to: picked).day ?? 0
        var day = calendar.date(byAdding: .day, value: offset, to: start) ?? start
        if zoom == .month, Self.start(.month, of: day) != start {
            // The 31st into a shorter month: its last day instead.
            day = calendar.date(byAdding: .day, value: -1,
                                to: calendar.date(byAdding: .month, value: 1, to: start)!)!
        }
        return min(day, today())
    }

    /// Hours logged on a day, every session type together.
    static func loggedHours(dayKey: String, statsByDay: [String: DailyStats],
                            types: SessionTypeStore) -> [ChartSegment] {
        ChartData.sessionSegments(dayKeys: [dayKey], statsByDay: statsByDay, sessionTypeStore: types)
    }
}

// MARK: - The page

/// The phone's one page. It looks at a day by default — the week's days
/// along the top as tabs, and under them the Day page as it always was —
/// and the bar's back button zooms out, to the week and then the month.
/// Tapping a day or a week zooms back in.
struct ZoomPage: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            ZoomHeader(state: state)
            Group {
                switch state.zoom {
                case .day:
                    VStack(spacing: 0) {
                        WeekStrip(state: state)
                        StretchPager(state: state, zoom: .day)
                    }
                case .week:
                    StretchPager(state: state, zoom: .week)
                case .month:
                    StretchPager(state: state, zoom: .month)
                }
            }
            // A new identity for each level, so changing it zooms. Within a
            // level the stretches sit side by side in one paged scroll.
            .id(state.zoom)
            #if os(macOS)
            // A plain cross-fade on the Mac: scaling a whole window's worth
            // of charts and rows every frame made the switch stutter.
            .transition(.opacity)
            #else
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
            #endif
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.background.ignoresSafeArea())
        #if os(iOS)
        .modifier(ZoomBar(state: state))
        #else
        .background { ZoomShortcuts(state: state) }
        #endif
    }
}

extension AppState {
    /// Out a level, or in one — animated as a zoom.
    func setZoom(_ zoom: CalendarZoom) {
        isAddMenuOpen = false
        zoomMotion = .zoom
        #if os(macOS)
        withAnimation(.easeOut(duration: 0.18)) { self.zoom = zoom }
        #else
        withAnimation(.snappy(duration: 0.28)) { self.zoom = zoom }
        #endif
    }

    /// A day or week tapped from the level above: that day picked, one level
    /// in.
    func zoomIn(to day: Date, level: CalendarZoom) {
        selectDay(day)
        setZoom(level)
    }

    /// A day picked at the same level — a tab, say — sliding over from the
    /// side it lies on.
    func slide(to day: Date) {
        let target = min(Calendar.current.startOfDay(for: day), CalendarPeriods.today())
        guard target != selectedDay else { return }
        isAddMenuOpen = false
        zoomMotion = target > selectedDay ? .forward : .back
        withAnimation(.snappy(duration: 0.3)) { selectDay(target) }
    }

    /// The next or previous day, week or month — never one wholly after
    /// today, nor a week or month before anything was recorded.
    func slide(by count: Int) {
        let target = CalendarPeriods.step(zoom, from: selectedDay, by: count)
        guard canSlide(to: target) else { return }
        slide(to: target)
    }

    func canSlide(to target: Date) -> Bool {
        if CalendarPeriods.start(zoom, of: target) > CalendarPeriods.today() { return false }
        guard zoom != .day, target < selectedDay else { return true }
        return firstRecordedDay.map {
            CalendarPeriods.start(zoom, of: target) >= CalendarPeriods.start(zoom, of: $0)
        } ?? false
    }
}

#if os(iOS)
/// The bar: the way up a level on the left, named for where it goes, as the
/// Calendar app's is; Search and Settings on the right.
private struct ZoomBar: ViewModifier {
    @Bindable var state: AppState

    func body(content: Content) -> some View {
        content
            .navigationTitle(CalendarPeriods.title(state.zoom, day: state.selectedDay))
            .toolbarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            .toolbarBackground(.hidden, for: .navigationBar)
            .phoneUtilityButtons(state)
            .toolbar {
                if let out = state.zoom.out {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            state.setZoom(out)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 17, weight: .semibold))
                                Text(CalendarPeriods.outLabel(state.zoom, day: state.selectedDay))
                                    .font(.system(size: 17))
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                            .foregroundStyle(Theme.textPrimary)
                            .padding(.horizontal, 4)
                        }
                        .accessibilityLabel("Zoom out to the \(out == .week ? "week" : "month")")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        state.openUtility(.search)
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(Theme.textPrimary)
                    }
                    .accessibilityLabel("Search")
                }
            }
    }
}

#endif

/// The level's title, and arrows a day, week or month back and forward.
/// Forward rests on the stretch holding today.
private struct ZoomHeader: View {
    @Bindable var state: AppState

    var body: some View {
        let day = state.selectedDay
        VStack(alignment: .leading, spacing: 6) {
        #if os(macOS)
        // The phone's navigation bar, drawn in the page: the way up a level
        // on the left, Search and Settings on the right.
        HStack(spacing: 8) {
            if let out = state.zoom.out {
                ZoomOutButton(label: CalendarPeriods.outLabel(state.zoom, day: day)) { state.setZoom(out) }
            } else {
                // Nothing to go up to from the month: its title takes the
                // button's place, and the row under it goes.
                title(day)
            }
            Spacer(minLength: 0)
            // The size of the foot's Today and +, so every button in the
            // column is one size.
            RoundGlassButton(symbol: "magnifyingglass", label: "Search") { state.openUtility(.search) }
            RoundGlassButton(symbol: "gearshape", label: "Settings") { state.openUtility(.settings) }
        }
        .frame(height: TodayButton.height)
        if state.zoom.out != nil {
            title(day)
                // Lined up with the back button's chevron above it.
                .padding(.leading, 18)
                .frame(height: GlassIconButton.height)
        }
        #else
        title(day)
            .frame(height: GlassIconButton.height)
        #endif
        }
        #if os(macOS)
        // The foot's margins: as far from the window's top and sides as
        // Today and + are from its foot and sides.
        .padding(.horizontal, 16)
        .padding(.top, 14)
        #else
        .padding(.horizontal, 20)
        .padding(.top, 4)
        #endif
        .padding(.bottom, 8)
    }

    private func title(_ day: Date) -> some View {
        Text(CalendarPeriods.title(state.zoom, day: day))
            .font(.system(size: 24, weight: .bold))
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - The stretches side by side

/// Every day, week or month from the first recorded up to today's, side by
/// side in one horizontal scroll that pages a stretch at a time — so a swipe
/// drags the next one in under the finger, as one long strip would. Only the
/// pages near the one showing are built. Kept in step with the picked day
/// both ways: paging picks a day, and picking one elsewhere scrolls to it.
private struct StretchPager: View {
    @Bindable var state: AppState
    let zoom: CalendarZoom
    @State private var position: Date?
    /// The width once a resize has stopped (macOS).
    @State private var settledWidth: CGFloat = 0

    init(state: AppState, zoom: CalendarZoom) {
        self.state = state
        self.zoom = zoom
        _position = State(initialValue: CalendarPeriods.start(zoom, of: state.selectedDay))
    }

    var body: some View {
        // Each page is held to exactly the pager's size and clipped to it, so
        // nothing on one can spill over its neighbours.
        GeometryReader { geo in
        pager(geo)
        #if os(macOS)
            // Rebuilt once a resize settles, landing squarely on the picked
            // page: a scroll view kept through a resize keeps its offset in
            // points, which leaves it part-way between two pages.
            .id(settledWidth)
            .task(id: geo.size.width) {
                guard geo.size.width != settledWidth else { return }
                try? await Task.sleep(for: .milliseconds(settledWidth == 0 ? 0 : 150))
                guard !Task.isCancelled else { return }
                settledWidth = geo.size.width
            }
        #endif
        }
        #if os(macOS)
        // The pages reach down behind the floating foot; their own scrolls
        // still keep their last rows clear of it.
        .ignoresSafeArea(.container, edges: .bottom)
        #endif
    }

    private func pager(_ geo: GeometryProxy) -> some View {
        ScrollViewReader { proxy in
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(pages, id: \.self) { start in
                    page(start, width: geo.size.width)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        // Today's stretch is the last; open there if the position is late.
        .defaultScrollAnchor(.trailing)
        .scrollIndicators(.hidden)
        .scrollPosition(id: $position)
        .onChange(of: position) { _, start in
            guard let start, start != CalendarPeriods.start(zoom, of: state.selectedDay) else { return }
            state.selectDay(CalendarPeriods.day(zoom, in: start, keeping: state.selectedDay))
        }
        .onChange(of: state.selectedDay) { _, day in
            let start = CalendarPeriods.start(zoom, of: day)
            guard position != start else { return }
            // The next or previous page slides over; anything further goes
            // straight there — scrolling would build every page in between.
            let pages = pages
            let distance = position.flatMap { from in
                pages.firstIndex(of: from).flatMap { a in pages.firstIndex(of: start).map { abs($0 - a) } }
            } ?? .max
            if distance <= 1 {
                withAnimation(.snappy(duration: 0.3)) { position = start }
            } else {
                var jump = Transaction()
                jump.disablesAnimations = true
                withTransaction(jump) {
                    position = start
                    proxy.scrollTo(start, anchor: .leading)
                }
            }
        }
        .modifier(SnapsToPage(pages: pages, width: geo.size.width) { target in
            withAnimation(.snappy(duration: 0.28)) { proxy.scrollTo(target, anchor: .leading) }
            // The page it lands on is the one picked, whether or not the
            // scroll position caught up with it.
            position = target
            if target != CalendarPeriods.start(zoom, of: state.selectedDay) {
                state.selectDay(CalendarPeriods.day(zoom, in: target, keeping: state.selectedDay))
            }
        })
        .task(id: "\(geo.size.width)x\(geo.size.height)") {
            // Opening — or a window resized — lands squarely on the picked
            // page, never part-way to it. Once more a moment later: on a
            // fresh launch the window is still settling at the first try.
            for delay in [50, 350] {
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled else { return }
                proxy.scrollTo(CalendarPeriods.start(zoom, of: state.selectedDay), anchor: .leading)
            }
        }
        }
    }

    /// The stretches, oldest first: back to the first recorded day, or at
    /// least a few back, and on to the one holding today.
    private var pages: [Date] {
        let calendar = Calendar.current
        let today = CalendarPeriods.today()
        let floor = calendar.date(byAdding: .day, value: -60, to: today)!
        let earliest = [state.firstRecordedDay ?? today, state.selectedDay, floor].min()!
        var starts: [Date] = []
        var start = CalendarPeriods.start(zoom, of: today)
        let first = CalendarPeriods.start(zoom, of: earliest)
        while start >= first {
            starts.append(start)
            start = CalendarPeriods.start(zoom, of: CalendarPeriods.step(zoom, from: start, by: -1))
        }
        return starts.reversed()
    }

    @ViewBuilder
    private func page(_ start: Date, width: CGFloat) -> some View {
        switch zoom {
        case .day: DayPage(state: state, day: start)
        case .week: WeekOverview(state: state, day: start, pageWidth: width)
        case .month: MonthOverview(state: state, day: start, pageWidth: width)
        }
    }
}

/// One day's page: the Day page as it always was, for any day.
private struct DayPage: View {
    let state: AppState
    let day: Date

    var body: some View {
        PeriodPage { size in
            TimelineView(.periodic(from: .now, by: 60)) { context in
                DayColumns(state: state, day: day,
                           pageWidth: size.width, viewportHeight: size.height,
                           now: context.date)
                    .historyLock(state.isHistoryLocked(from: day, now: context.date), state: state)
            }
        }
    }
}

// MARK: - Day: the week's days as tabs

/// The week's seven days as tabs over the Day page, the picked one filled,
/// as the Calendar app has them. A swipe across moves a week.
private struct WeekStrip: View {
    @Bindable var state: AppState

    var body: some View {
        let today = CalendarPeriods.today()
        HStack(spacing: 0) {
            ForEach(CalendarPeriods.stripDays(state.selectedDay), id: \.self) { day in
                let isSelected = day == state.selectedDay
                let isToday = day == today
                let isFuture = day > today
                Button {
                    state.slide(to: day)
                } label: {
                    VStack(spacing: 5) {
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                        Text("\(Calendar.current.component(.day, from: day))")
                            .font(.system(size: 18, weight: isSelected || isToday ? .bold : .medium))
                            .monospacedDigit()
                            .foregroundStyle(numberColor(isSelected: isSelected, isToday: isToday, isFuture: isFuture))
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(isSelected
                                                      ? (isToday ? Theme.accent : Theme.textPrimary)
                                                      : Color.clear))
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isFuture)
                .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 16)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    let dx = value.translation.width
                    guard abs(dx) > 50, abs(dx) > abs(value.translation.height) else { return }
                    // Seven days at a time, forward no further than today.
                    let target = Calendar.current.date(byAdding: .day, value: dx < 0 ? 7 : -7,
                                                       to: state.selectedDay)!
                    state.slide(to: target)
                }
        )
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.divider).frame(height: 1)
        }
    }

    private func numberColor(isSelected: Bool, isToday: Bool, isFuture: Bool) -> Color {
        if isSelected { return Theme.onFill }
        if isToday { return Theme.accent }
        return isFuture ? Theme.textTertiary : Theme.textPrimary
    }
}

// MARK: - Week

/// A week at a glance: each of its days as a timeline, a tap away from that
/// day, then the week's figures — sleep, habits and the session types —
/// as the summaries draw them.
private struct WeekOverview: View {
    @Bindable var state: AppState
    let day: Date
    let pageWidth: CGFloat

    var body: some View {
        ScrollView {
            if pageWidth > 0 {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    let now = context.date
                    let week = CalendarPeriods.weekRow(day, now: now)
                    let statsByDay = SummaryView.statsByDay(state)
                    let width = DaySummaryLayout.contentWidth(pageWidth: pageWidth)
                    VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Days")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .padding(.bottom, PeriodLayout.headingGap)
                        VStack(spacing: 4) {
                            ForEach(week.days) { day in
                                WeekDayRow(state: state, day: day, statsByDay: statsByDay,
                                           width: width, now: now)
                            }
                        }
                    }
                    .frame(width: width, alignment: .leading)
                    .padding(.top, 16)
                    .frame(maxWidth: .infinity)

                    Rectangle()
                        .fill(Theme.divider)
                        .frame(width: width, height: 1)
                        .padding(.top, PeriodLayout.sectionRuleGap)
                        .frame(maxWidth: .infinity)

                    PeriodCard(state: state, kind: .span(.week),
                               period: SummaryRange.elapsed(week, today: now),
                               statsByDay: statsByDay, pageWidth: pageWidth, now: now,
                               lockedBefore: state.historyLockedBefore(now: now), omitsDays: true)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One day of the week: its name and date, its hours as a timeline, and what
/// it logged. Tapping it opens the day.
private struct WeekDayRow: View {
    let state: AppState
    let day: DayRow
    let statsByDay: [String: DailyStats]
    let width: CGFloat
    let now: Date

    static let labelWidth: CGFloat = 52

    var body: some View {
        let isFuture = day.date > CalendarPeriods.today(now)
        Button {
            state.zoomIn(to: day.date, level: .day)
        } label: {
            HStack(spacing: 10) {
                // "M 30", on one line.
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(day.date.formatted(.dateTime.weekday(.narrow)))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(day.isToday ? Theme.accent : Theme.textTertiary)
                        .frame(width: 14, alignment: .leading)
                    Text("\(day.dayNumber)")
                        .font(.system(size: 17, weight: day.isToday ? .bold : .semibold))
                        .monospacedDigit()
                        .foregroundStyle(day.isToday ? Theme.accent : Theme.textPrimary)
                }
                .frame(width: Self.labelWidth, alignment: .leading)
                if isFuture {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Theme.cellEmpty.opacity(0.5))
                        .frame(height: 14)
                        .frame(maxWidth: .infinity)
                } else {
                    DayBlocksTimeline(
                        blockColors: DaySummary.blockColors(state: state, dayKey: day.key,
                                                            stats: statsByDay[day.key],
                                                            isToday: day.isToday, now: now),
                        width: width - Self.labelWidth - 10,
                        nowMinutes: day.isToday ? TimeFormatting.minutesFromMidnight(of: now) : nil
                    )
                    // Held to its column: the timeline's ticks have a floor
                    // width and would otherwise run off the edge.
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
                    .layoutPriority(-1)
                }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
    }
}

// MARK: - Month

/// A month as a calendar: each day with a bar of what it logged, in its
/// session types' colours. Tapping a day opens that day; under the calendar,
/// the month's figures.
private struct MonthOverview: View {
    @Bindable var state: AppState
    let day: Date
    let pageWidth: CGFloat

    var body: some View {
        ScrollView {
            if pageWidth > 0 {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    let now = context.date
                    let month = CalendarPeriods.monthRow(day, now: now)
                    let statsByDay = SummaryView.statsByDay(state)
                    let width = DaySummaryLayout.contentWidth(pageWidth: pageWidth)
                    VStack(spacing: 0) {
                    MonthCalendar(state: state, month: month, statsByDay: statsByDay, now: now)
                        .frame(width: width)
                        .padding(.top, 12)
                        .frame(maxWidth: .infinity)

                    Rectangle()
                        .fill(Theme.divider)
                        .frame(width: width, height: 1)
                        .padding(.top, PeriodLayout.sectionRuleGap)
                        .frame(maxWidth: .infinity)

                    PeriodCard(state: state, kind: .span(.month),
                               period: SummaryRange.elapsed(month, today: now),
                               statsByDay: statsByDay, pageWidth: pageWidth, now: now,
                               lockedBefore: state.historyLockedBefore(now: now), omitsDays: true)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The month's weeks, Monday first. Each day shows its date and, under it, a
/// bar of its logged hours split by type — the month's busiest day running
/// the cell's width. The week holding the picked day is shaded.
struct MonthCalendar: View {
    let state: AppState
    let month: PeriodRow
    let statsByDay: [String: DailyStats]
    let now: Date

    var body: some View {
        let calendar = Calendar.current
        let today = CalendarPeriods.today(now)
        let lead = (calendar.component(.weekday, from: month.start) + 5) % 7
        let cells: [DayRow?] = Array(repeating: nil, count: lead) + month.days.map { Optional($0) }
        let weeks = stride(from: 0, to: cells.count, by: 7).map { start in
            (0..<7).map { start + $0 < cells.count ? cells[start + $0] : nil }
        }
        let logged = Dictionary(uniqueKeysWithValues: month.days.map {
            ($0.key, CalendarPeriods.loggedHours(dayKey: $0.key, statsByDay: statsByDay,
                                                 types: state.sessionTypeStore))
        })
        let busiest = max(1, logged.values.map { $0.reduce(0) { $0 + $1.value } }.max() ?? 1)
        let pickedWeek = DayKey.startOfWeek(containing: state.selectedDay)

        VStack(spacing: 4) {
            HStack(spacing: 0) {
                ForEach(Array(CalendarPeriods.weekDays(month.start).enumerated()), id: \.offset) { _, day in
                    Text(day.formatted(.dateTime.weekday(.narrow)))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 4)
            ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                let monday = week.compactMap { $0 }.first.map { DayKey.startOfWeek(containing: $0.date) }
                HStack(spacing: 0) {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                        if let day {
                            dayCell(day, segments: logged[day.key] ?? [], busiest: busiest,
                                    isFuture: day.date > today)
                        } else {
                            Color.clear.frame(maxWidth: .infinity, minHeight: 62)
                        }
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(monday == pickedWeek ? Theme.card : .clear)
                )
            }
        }
    }

    /// The habits a day's second bar counts, with habits switched on.
    private var habits: [Habit] {
        state.preferences.habitsEnabled ? state.habitStore.enabledHabits : []
    }

    private func dayCell(_ day: DayRow, segments: [ChartSegment], busiest: Double,
                         isFuture: Bool) -> some View {
        Button {
            state.zoomIn(to: day.date, level: .day)
        } label: {
            VStack(spacing: 6) {
                Text("\(day.dayNumber)")
                    .font(.system(size: 16, weight: day.isToday ? .bold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(day.isToday ? Theme.onFill
                                     : isFuture ? Theme.textTertiary : Theme.textPrimary)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(day.isToday ? Theme.accent : .clear))
                GeometryReader { geo in
                    let total = segments.reduce(0) { $0 + $1.value }
                    let full = geo.size.width * min(1, total / busiest)
                    HStack(spacing: 0) {
                        ForEach(segments) { segment in
                            segment.color
                                .frame(width: total > 0 ? full * segment.value / total : 0)
                        }
                    }
                    .frame(width: geo.size.width, alignment: .leading)
                    .background(Theme.cellEmpty.opacity(isFuture ? 0 : 1))
                    .clipShape(Capsule())
                }
                .frame(height: 5)
                .padding(.horizontal, 7)
                // The habits kept, each in its colour: the whole bar is
                // every habit kept.
                if !habits.isEmpty {
                    let kept = isFuture ? [] : ChartData.habitSegments(habits: habits, habitStore: state.habitStore,
                                                                       dayKeys: [day.key])
                    GeometryReader { geo in
                        let slot = geo.size.width / CGFloat(habits.count)
                        HStack(spacing: 0) {
                            ForEach(kept) { segment in
                                segment.color.frame(width: slot * segment.value)
                            }
                        }
                        .frame(width: geo.size.width, alignment: .leading)
                        .background(Theme.cellEmpty.opacity(isFuture ? 0 : 1))
                        .clipShape(Capsule())
                    }
                    .frame(height: 5)
                    .padding(.horizontal, 7)
                    .padding(.top, -2)
                }
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
    }
}

// MARK: - The foot's Today

/// A day, week or month back and forward, as one glass pair in the foot
/// beside +. Forward rests on the stretch holding today.
struct ZoomStepButtons: View {
    @Bindable var state: AppState

    var body: some View {
        let day = state.selectedDay
        let canGoBack = state.canSlide(to: CalendarPeriods.step(state.zoom, from: day, by: -1))
        let canGoForward = state.canSlide(to: CalendarPeriods.step(state.zoom, from: day, by: 1))
        HStack(spacing: 0) {
            button("chevron.left", label: "Previous", enabled: canGoBack) { state.slide(by: -1) }
            button("chevron.right", label: "Next", enabled: canGoForward) { state.slide(by: 1) }
        }
        .padding(.horizontal, 4)
        .glassPill()
    }

    private func button(_ symbol: String, label: String, enabled: Bool,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 48, height: TodayButton.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }
}

/// Back to today, from any level or any day, as the Calendar app's Today is
/// — floating glass, as Apple's own apps draw it.
struct TodayButton: View {
    @Bindable var state: AppState

    static let height: CGFloat = 50

    var body: some View {
        let isHome = state.zoom == .day && state.isSelectedDayToday
        Button {
            if state.zoom == .day {
                state.slide(to: Date())
            } else {
                state.selectDay(Date())
                state.setZoom(.day)
            }
        } label: {
            Text("Today")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(isHome ? Theme.textSecondary : Theme.textPrimary)
                .padding(.horizontal, 22)
                .frame(height: Self.height)
                .contentShape(Capsule())
                .glassPill()
        }
        .buttonStyle(.plain)
    }
}

#if os(macOS)
/// The page's keys on the Mac: ← and → a day, week or month, ⌘↑ and ⌘↓ out
/// a level and in again, ⌘T back to today.
private struct ZoomShortcuts: View {
    @Bindable var state: AppState

    var body: some View {
        Group {
            Button("Previous") { state.slide(by: -1) }
                .keyboardShortcut(.leftArrow, modifiers: [])
            Button("Next") { state.slide(by: 1) }
                .keyboardShortcut(.rightArrow, modifiers: [])
            Button("Zoom Out") { if let out = state.zoom.out { state.setZoom(out) } }
                .keyboardShortcut(.upArrow, modifiers: .command)
            Button("Zoom In") {
                if let level = CalendarZoom(rawValue: state.zoom.rawValue - 1) { state.setZoom(level) }
            }
            .keyboardShortcut(.downArrow, modifiers: .command)
            Button("Today") {
                state.selectDay(Date())
                state.setZoom(.day)
            }
            .keyboardShortcut("t", modifiers: .command)
        }
        .opacity(0)
        .accessibilityHidden(true)
    }
}

/// The way up a level, as a back button: the chevron and the level's name in
/// one glass capsule, the size of the bar's other buttons.
private struct ZoomOutButton: View {
    let label: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
                Text(label)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(isHovered ? Theme.textPrimary : Theme.textPrimary.opacity(0.85))
            .padding(.horizontal, 18)
            .frame(height: TodayButton.height)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassPill()
        .onHover { isHovered = $0 }
        .help("Zoom out (⌘↑)")
        .accessibilityLabel("Zoom out to \(label)")
    }
}
/// One icon in its own glass circle, the size of the foot's buttons.
private struct RoundGlassButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(isHovered ? Theme.textPrimary : Theme.textPrimary.opacity(0.85))
                .frame(width: TodayButton.height, height: TodayButton.height)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassPill(in: Circle())
        .onHover { isHovered = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}
#endif

/// Paging that always lands on a page. A trackpad's swipe on the Mac can
/// leave a paged scroll resting between two pages; once the fingers lift,
/// this carries it on to the page the swipe was heading for — or back, if it
/// barely moved.
private struct SnapsToPage: ViewModifier {
    let pages: [Date]
    let width: CGFloat
    let scrollTo: (Date) -> Void
    @State private var offset: CGFloat = 0
    @State private var startOffset: CGFloat = 0
    /// Set once the person has scrolled it themselves: the jump to the
    /// picked page on opening must be left alone.
    @State private var hasScrolled = false
    /// A finger still on the trackpad: never snapped out from under it.
    @State private var isHeld = false

    func body(content: Content) -> some View {
        #if os(macOS)
        if #available(macOS 15, *) {
            content
                .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.x }) { _, x in
                    offset = x
                }
                .onScrollPhaseChange { old, new in
                    isHeld = new == .interacting || new == .tracking
                    switch new {
                    case .interacting, .tracking:
                        if old != .interacting, old != .tracking { startOffset = offset }
                        hasScrolled = true
                    case .decelerating:
                        hasScrolled = true
                    default:
                        break
                    }
                    if old == .interacting || old == .tracking, new != .interacting, new != .tracking {
                        snap()
                    } else if new == .idle, hasScrolled, !isAligned {
                        snap(nearest: true)
                    }
                }
                // Whatever the phases did or didn't say — a mouse wheel, a
                // flick cut short — once the strip has sat still a moment
                // part-way between two pages, it goes to the nearer.
                // A window being resized moves the offset too, but that's
                // not a swipe to snap: the pager is rebuilt once it settles.
                .onChange(of: width) { hasScrolled = false }
                .task(id: offset) {
                    guard hasScrolled, !isHeld, !isAligned else { return }
                    try? await Task.sleep(for: .milliseconds(180))
                    guard !Task.isCancelled, !isHeld, !isAligned else { return }
                    snap(nearest: true)
                }
        } else {
            content
        }
        #else
        // The phone's paging already lands on a page.
        content
        #endif
    }

    /// Whether the strip is resting squarely on a page.
    private var isAligned: Bool {
        guard width > 0 else { return true }
        let rest = offset.truncatingRemainder(dividingBy: width)
        return min(abs(rest), abs(width - abs(rest))) < 1
    }

    /// Past a sixth of a page in either direction goes on to the next page
    /// that way; less goes back to where the swipe began.
    private func snap(nearest: Bool = false) {
        guard width > 0, !pages.isEmpty else { return }
        let index: Int
        if nearest {
            index = Int((offset / width).rounded())
        } else {
            let start = Int((startOffset / width).rounded())
            let moved = offset - CGFloat(start) * width
            index = start + (moved > width / 6 ? 1 : moved < -width / 6 ? -1 : 0)
        }
        let clamped = min(max(0, index), pages.count - 1)
        scrollTo(pages[clamped])
    }
}

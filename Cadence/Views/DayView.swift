import SwiftUI

struct DayView: View {
    @Bindable var state: AppState

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                switch state.dayDisplayMode {
                case .time:
                    TimelineView(.periodic(from: .now, by: 15)) { context in
                        DayGrid(state: state, now: context.date)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .sessions:
                    DaySessionsPane(state: state)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .hybrid:
                    if DayPageLayout.hybridUsesColumns(width: geo.size.width) {
                        HStack(spacing: 0) {
                            TimelineView(.periodic(from: .now, by: 15)) { context in
                                DayGrid(state: state, now: context.date)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                            Rectangle().fill(Theme.divider).frame(width: 1)

                            DaySessionsPane(state: state)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    } else {
                        DayHybridScroll(state: state, width: geo.size.width)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }

                Rectangle().fill(Theme.divider).frame(height: 1)

                // The bottom bar's progress bar matches the grid's cell size,
                // as the other pages' rows do.
                let gridWidth = state.dayDisplayMode == .hybrid
                    && DayPageLayout.hybridUsesColumns(width: geo.size.width)
                    ? (geo.size.width - 1) / 2
                    : geo.size.width
                DayBottomBar(state: state, cellHeight: DayGridLayout.matchingCell(pageWidth: gridWidth))
            }
        }
    }
}

enum DayPageLayout {
    /// At this width, each side keeps enough room for a useful grid and a
    /// readable summary list. Narrower layouts become one vertical document.
    static let hybridColumnMinimumWidth: CGFloat = 760

    static func hybridUsesColumns(width: CGFloat) -> Bool {
        width >= hybridColumnMinimumWidth
    }
}

/// Compact Hybrid layout: the complete time grid followed by today's
/// sessions in one scroll view, rather than two independently scrolling panes.
private struct DayHybridScroll: View {
    let state: AppState
    let width: CGFloat

    var body: some View {
        ScrollView {
            TimelineView(.periodic(from: .now, by: 15)) { context in
                DayGrid(state: state, now: context.date, embeddedWidth: width)
            }

            Rectangle().fill(Theme.divider).frame(height: 1)

            DaySessionsContent(state: state)
        }
    }
}

/// Today's finished sessions and how each one felt. Shown on its own in
/// "Sessions", and beside the grid in a wide "Hybrid" layout.
private struct DaySessionsPane: View {
    let state: AppState

    var body: some View {
        ScrollView {
            DaySessionsContent(state: state)
        }
    }
}

/// Scroll-free session-list content, reused by the standalone pane and the
/// compact Hybrid page's shared scroll view.
private struct DaySessionsContent: View {
    let state: AppState

    var body: some View {
        let entries = state.statsStore.today.sessionLog
        if entries.isEmpty {
            Text("No sessions yet today")
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
        } else {
            SessionSummaryList(
                entries: entries,
                typeStore: state.sessionTypeStore,
                onSelect: { state.editReflection(for: $0) }
            )
            .padding(20)
        }
    }
}

/// Shared geometry for the Day grid. Its resolved cell size is also the
/// reference the Week / Habit / Sleep rows match so all pages read as one
/// system and show consistent row heights at any window size.
enum DayGridLayout {
    static let cellGap: CGFloat = 5
    static let groupGap: CGFloat = 15
    static let rowGap: CGFloat = 5
    static let labelWidth: CGFloat = 64
    static let labelGap: CGFloat = 14
    /// The cell size every page aims for. Row size is driven by width alone,
    /// so a shorter window scrolls instead of shrinking its rows.
    static let standardCell: CGFloat = 24

    struct Resolution {
        let cell: CGFloat
        let needsScroll: Bool
    }

    /// The size a cell wants based on fitting 12 columns across `totalWidth`
    /// (the full view width, before the 20pt side padding).
    static func widthCell(totalWidth: CGFloat) -> CGFloat {
        (totalWidth - 40 - labelWidth - labelGap - 2 * groupGap - 9 * cellGap) / 12
    }

    /// The cell size for a page of this width: the standard size, shrunk only
    /// when the window is too narrow to fit 12 columns at it. Height never
    /// affects the size — see `resolve`.
    static func cell(forWidth totalWidth: CGFloat) -> CGFloat {
        max(6, min(standardCell, widthCell(totalWidth: totalWidth)))
    }

    /// The Day grid's cell size plus whether 24 rows fit the available height.
    /// Rows keep their size when they don't fit; the grid scrolls instead.
    static func resolve(gridWidth: CGFloat, gridHeight: CGFloat) -> Resolution {
        let cell = cell(forWidth: gridWidth)
        let needed = 24 * cell + 23 * rowGap + 24
        return Resolution(cell: cell, needsScroll: needed > gridHeight)
    }

    /// The Day grid's cell size, for the other pages to match their rows to.
    static func matchingCell(pageWidth: CGFloat) -> CGFloat {
        cell(forWidth: pageWidth)
    }
}

/// 24 hour rows × 12 five-minute cells, grouped in threes (15-minute groups),
/// hour labels on the right, and the current block highlighted.
private struct DayGrid: View {
    let state: AppState
    let now: Date
    /// Set when a parent ScrollView owns vertical scrolling. This lets the
    /// grid resolve its cells without nesting another vertical scroll view.
    var embeddedWidth: CGFloat?

    private let cellGap = DayGridLayout.cellGap
    private let groupGap = DayGridLayout.groupGap
    private let rowGap = DayGridLayout.rowGap
    private let labelWidth = DayGridLayout.labelWidth
    private let labelGap = DayGridLayout.labelGap

    var body: some View {
        let blocks = DayTimeline.blockTypes(
            for: now,
            log: state.statsStore.today.sessionLog,
            activeSession: state.activeSession.map { ($0.typeId, $0.startDate) },
            sleepIntervals: state.sleepStore.intervals(forDayKey: DayRows.key(for: now)),
            now: now
        )
        // Dimmed blocks ahead of now: while the New Session panel is open,
        // the session being defined — so its length is visible on the grid
        // before it starts. Otherwise the active session's remaining planned
        // time. The pending one wins because starting it would replace the
        // session currently running.
        let pendingSeconds = state.activePanel == .newSession ? state.resolvedDuration() : 0
        let preview: (typeId: String, end: Date)? = pendingSeconds > 0
            ? (state.selectedTypeId, now.addingTimeInterval(pendingSeconds))
            : state.activeSession.map { ($0.typeId, $0.targetEndDate) }
        let projected: [String?] = preview.map { session in
            DayTimeline.projectedBlocks(
                for: now,
                session: session,
                actual: blocks,
                now: now
            )
        } ?? Array(repeating: nil, count: DayTimeline.blocksPerDay)
        // Meetings still to come, sketched in so the shape of the rest of the
        // day is visible before anything has been logged into it.
        let upcoming = DayTimeline.calendarPreview(
            for: now,
            events: state.calendarService.timedEventsToday.map { ($0.startDate, $0.endDate) },
            actual: blocks,
            projected: projected,
            now: now
        )
        let calendar = Calendar.current
        let currentBlock = (calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)) / 5

        if let embeddedWidth {
            grid(
                cell: DayGridLayout.cell(forWidth: embeddedWidth),
                blocks: blocks,
                projected: projected,
                upcoming: upcoming,
                currentBlock: currentBlock
            )
        } else {
            GeometryReader { geo in
                let resolution = DayGridLayout.resolve(gridWidth: geo.size.width, gridHeight: geo.size.height)
                let grid = grid(cell: resolution.cell, blocks: blocks, projected: projected,
                                upcoming: upcoming, currentBlock: currentBlock)

                if resolution.needsScroll {
                    ScrollView { grid }
                } else {
                    grid.frame(maxHeight: .infinity)
                }
            }
        }
    }

    private func grid(cell: CGFloat, blocks: [String?], projected: [String?],
                      upcoming: DayTimeline.CalendarPreview, currentBlock: Int) -> some View {
        VStack(spacing: rowGap) {
            ForEach(0..<24, id: \.self) { hour in
                hourRow(hour: hour, cell: cell, blocks: blocks, projected: projected,
                        upcoming: upcoming, currentBlock: currentBlock)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }

    private func hourRow(hour: Int, cell: CGFloat, blocks: [String?], projected: [String?],
                         upcoming: DayTimeline.CalendarPreview, currentBlock: Int) -> some View {
        let isCurrentHour = currentBlock / 12 == hour
        return HStack(spacing: 0) {
            EdgeTab(side: .leading, height: min(24, cell * 0.85))
                .opacity(isCurrentHour ? 1 : 0)
            Spacer(minLength: 0)

            Text(hourLabel(hour))
                .font(.system(size: 14, weight: isCurrentHour ? .bold : .regular))
                .foregroundStyle(isCurrentHour ? Theme.textPrimary : Theme.textSecondary)
                .frame(width: labelWidth, alignment: .leading)
                .padding(.trailing, labelGap)

            HStack(spacing: groupGap) {
                ForEach(0..<4, id: \.self) { group in
                    HStack(spacing: cellGap) {
                        ForEach(0..<3, id: \.self) { slot in
                            let index = hour * 12 + group * 3 + slot
                            blockCell(index: index, size: cell, typeId: blocks[index],
                                      projectedTypeId: projected[index],
                                      isUpcomingEvent: upcoming.blocks[index],
                                      showsEventIcon: upcoming.iconBlocks.contains(index),
                                      isCurrent: index == currentBlock)
                        }
                    }
                }
            }

            Spacer(minLength: 0)
            EdgeTab(side: .trailing, height: min(24, cell * 0.85))
                .opacity(isCurrentHour ? 1 : 0)
        }
        .frame(height: cell)
    }

    private func blockColor(_ typeId: String) -> Color {
        typeId == DayTimeline.sleepTypeId
            ? Theme.nightDim
            : state.sessionTypeStore.displayConfig(for: typeId)?.color ?? Theme.cellEmpty
    }

    private func blockCell(index: Int, size: CGFloat, typeId: String?, projectedTypeId: String?,
                           isUpcomingEvent: Bool, showsEventIcon: Bool, isCurrent: Bool) -> some View {
        // Solid where a session/sleep actually landed; dimmed where the active
        // session still plans to reach; grey where a meeting is due; empty
        // otherwise.
        let fill: Color = if let typeId {
            blockColor(typeId)
        } else if let projectedTypeId {
            blockColor(projectedTypeId).opacity(0.5)
        } else if isUpcomingEvent {
            Theme.cellCalendar
        } else {
            Theme.cellEmpty
        }
        return RoundedRectangle(cornerRadius: Theme.radius)
            .fill(fill)
            .frame(width: size, height: size)
            .overlay {
                // The event's first block is badged so a grey run reads as a
                // meeting rather than as some other kind of empty.
                if showsEventIcon {
                    TypeIcon(symbol: "calendar", size: size * 0.62)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .overlay {
                if isCurrent {
                    RoundedRectangle(cornerRadius: Theme.radius)
                        .strokeBorder(Color.white, lineWidth: 2.5)
                        .padding(-2)
                }
            }
    }

    private func hourLabel(_ hour: Int) -> String {
        // Only midnight and noon carry am/pm; the rest are bare hours.
        switch hour {
        case 0: "12am"
        case 12: "12pm"
        case 1...11: "\(hour)"
        default: "\(hour - 12)"
        }
    }
}

/// How much of the active session's planned length has elapsed — the top row
/// of the active-session container, above its name and controls. Full (and
/// held there) once the session runs into overtime.
private struct SessionProgressBar: View {
    let progress: Double
    let color: Color
    /// Matches a Day grid cell, so the bar reads as one grid row.
    var height: CGFloat = DayGridLayout.standardCell

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(Theme.cellEmpty)
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(color)
                    .frame(width: min(1, max(0, progress)) * geo.size.width)
            }
        }
        .frame(height: height)
    }
}

/// Idle ("No Session Active" + Start Session, or the idle reminder in its
/// place) or the active-session controls, plus the "Recommend next" row and
/// the inline posture prompt.
private struct DayBottomBar: View {
    @Bindable var state: AppState
    /// The Day grid's cell size — the progress bar's height.
    var cellHeight: CGFloat = DayGridLayout.standardCell

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let prompt = state.posturePrompt {
                postureBanner(prompt)
            }

            if let session = state.activeSession,
               let config = state.sessionTypeStore.config(for: session.typeId) {
                // Reading `remaining` ties the bar to the timer's tick.
                let _ = state.timerEngine.remaining
                SessionProgressBar(progress: session.progress, color: config.color, height: cellHeight)
                    // Extra room under the bar so it reads as its own row
                    // rather than crowding the session name below it.
                    .padding(.bottom, 8)
                activeRow(session: session, config: config)
                detailRow(session: session, config: config)
            } else if state.isIdleNudgeVisible {
                // The reminder stands in for the idle row rather than
                // stacking above it — there's nothing else to say when
                // there's no session running.
                idleNudgeBanner
            } else {
                idleRow
            }

            recommendRow
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
    }

    private var idleRow: some View {
        HStack(spacing: 8) {
            Text("No Session Active")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .scalableTitle()
            Spacer(minLength: 8)
            ChipButton(label: "Start Session") {
                state.activePanel = .newSession
            }
        }
    }

    private func activeRow(session: Session, config: SessionTypeConfig) -> some View {
        let nameBlock = HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: Theme.radius)
                .fill(config.color)
                .frame(width: 34, height: 34)
                .overlay {
                    TypeIcon(symbol: config.icon, size: 17)
                        .foregroundStyle(Theme.onFill)
                }
            Text(config.name)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .scalableTitle()
        }

        return ViewThatFits(in: .horizontal) {
            // Wide: name and all controls on one line.
            HStack(spacing: 12) {
                nameBlock
                Spacer(minLength: 8)
                controlButtons(config: config)
            }
            // Narrow: name on top, controls wrap onto the next line(s).
            VStack(alignment: .leading, spacing: 12) {
                nameBlock
                FlowLayout(spacing: 8) { controlButtons(config: config) }
            }
        }
    }

    /// While the sit/stand clock is running, the third chip drives the desk
    /// rather than the session: standing up is the thing you want one click
    /// away mid-session, and its label names the move to make. Types without
    /// the clock keep the session switch there.
    @ViewBuilder private func controlButtons(config: SessionTypeConfig) -> some View {
        ChipButton(label: "-5m") { state.subtractFiveMinutes() }
        ChipButton(label: "+5m") { state.addFiveMinutes() }
        if config.sitStandEnabled, state.sitStandManager.isActive {
            ChipButton(label: state.sitStandManager.currentPhase.next == .stand ? "Stand up" : "Sit down") {
                state.acceptPostureSwitch()
            }
        } else {
            ChipButton(label: "Switch") { state.beginSwitch() }
        }
        ChipButton(label: "End") { state.endSession() }
    }

    private func detailRow(session: Session, config: SessionTypeConfig) -> some View {
        // Reading `remaining` ties this row to the timer's tick.
        let _ = state.timerEngine.remaining
        var parts: [String] = []
        if state.isInOvertime {
            parts.append("+\(max(1, Int(session.overtime / 60)))m over")
        } else {
            parts.append("until \(session.targetEndDate.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute()))")
        }
        parts.append("\(Int(session.elapsed / 60)) / \(Int(session.totalDuration / 60))m")
        if config.sitStandEnabled, state.sitStandManager.isActive {
            let minutes = max(0, Int(state.sitStandManager.phaseRemaining / 60))
            let next = state.sitStandManager.currentPhase.next == .stand ? "stand" : "sit"
            parts.append("\(minutes)m until \(next)")
        }
        return Text(parts.joined(separator: "  •  "))
            .font(.system(size: 17))
            .foregroundStyle(Theme.textSecondary)
    }

    private var recommendRow: some View {
        HStack(spacing: 10) {
            Text("Recommend next")
                .font(.system(size: 17))
                .foregroundStyle(Theme.textSecondary)
            if let suggestion = state.suggestedNextSession() {
                Button {
                    state.startSuggestedSession()
                } label: {
                    HStack(spacing: 7) {
                        Text(suggestion.config.name)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                    }
                }
                .buttonStyle(.plain)
                .help(suggestion.reason ?? "")
            }
        }
    }

    private var idleNudgeBanner: some View {
        banner(icon: "bell.badge", message: "You're working without a session") {
            ChipButton(label: "Start Session", prominent: true) {
                state.dismissIdleNudge()
                state.activePanel = .newSession
            }
            ChipButton(label: "Dismiss") { state.dismissIdleNudge() }
        }
    }

    private func postureBanner(_ prompt: PosturePhase) -> some View {
        banner(icon: prompt.icon, message: "Time to \(prompt == .stand ? "stand up" : "sit down")") {
            ChipButton(label: prompt == .stand ? "Stand up" : "Sit down", prominent: true) {
                state.acceptPostureSwitch()
            }
            ChipButton(label: "Dismiss") { state.dismissPosturePrompt() }
        }
    }

    /// Inline banner. The message and its buttons share one row whenever the
    /// window is wide enough to fit them at full size; otherwise the message
    /// takes its own line so the text never gets squeezed into a
    /// one-character column, and the buttons wrap below it.
    private func banner<Buttons: View>(
        icon: String,
        message: String,
        @ViewBuilder buttons: () -> Buttons
    ) -> some View {
        let messageRow = HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(Theme.accent)
            Text(message)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        return ViewThatFits(in: .horizontal) {
            // Wide: message left, buttons right, one row.
            HStack(spacing: 12) {
                messageRow
                Spacer(minLength: 12)
                HStack(spacing: 8) { buttons() }
            }
            // Narrow: message above its buttons.
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 0) {
                    messageRow
                    Spacer(minLength: 0)
                }
                FlowLayout(spacing: 8) { buttons() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.chip.opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }
}

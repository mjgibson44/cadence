import SwiftUI

/// The Day Planner: how today should go, and the plan for it. The app's
/// first page each working day — it comes up when you sit down, or when you
/// first open Cadence, until the day is started or waved off — and the one
/// place the planner is started, paused, resumed and ended, from + or the
/// Day page's planner row.
///
/// Everything arrives as the ideal day has it, so most mornings are a glance
/// and one press: when to finish, whether there's a workout and on which
/// side of lunch, and when lunch and the workout are. Changing any of them
/// redraws the plan on the spot, and changes only today.
///
/// The day starts when it's started here — at six if you're up at six.
struct MorningSheet: View {
    @Bindable var state: AppState
    /// The kind of day the plan is drawn from.
    private let choice: AppState.MorningChoice
    @State private var showsSkipped = false
    /// When today should finish, if not at the ideal day's end.
    @State private var endMinute: Int?
    /// Today's lunch and workout.
    @State private var setup: DaySetup
    private let isStarted: Bool

    init(state: AppState) {
        self.state = state
        let context = state.todayContext
        isStarted = context.startedAt != nil
        _endMinute = State(initialValue: isStarted ? context.endMinute : nil)
        // The kind of day isn't asked any more: what it was, or the guess.
        let choice = isStarted ? AppState.MorningChoice(context.resolvedDayType)
            : AppState.MorningChoice(state.dayTypeGuess().dayType)
        self.choice = choice
        _setup = State(initialValue: (isStarted ? context.setup : nil)
            ?? state.usualSetup(for: choice.dayType))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Planner for \(Date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .scalableTitle()
                Spacer(minLength: 8)
                IconButton(symbol: "arrow.clockwise", size: 18, box: 30) {
                    state.refreshCalendar()
                }
                .help("Check the calendar again")
                .accessibilityLabel("Refresh calendar")
                IconButton(symbol: "xmark", size: 20, box: 30) {
                    if isStarted { state.activePanel = nil } else { state.deferMorning() }
                }
                .padding(.trailing, -5)
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 20)
            .sheetContentWidth()

            Rectangle().fill(Theme.divider).frame(height: 1)

            ScrollView {
                content
                    .padding(.horizontal, 24)
                    .padding(.vertical, 24)
                    .sheetContentWidth()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        // Fresh from the calendar's accounts every time it opens, so an event
        // added a minute ago is in the plan you're looking at.
        .onAppear { state.refreshCalendar() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SheetFooter(
                primaryLabel: primaryLabel,
                showArrow: true,
                cancelLabel: isStarted ? "Close" : "Not today",
                onCancel: { isStarted ? (state.activePanel = nil) : state.skipMorning() },
                onPrimary: {
                    // Only what was changed is kept for the day, so the rest
                    // follows the ideal day if that changes.
                    let usual = state.usualSetup(for: choice.dayType)
                    state.startDayPlanner(as: choice, endMinute: endMinute,
                                          setup: setup == usual ? nil : setup)
                }
            )
        }
    }

    /// Start, Update, or bring an ended day back — whichever the day is
    /// ready for.
    private var primaryLabel: String {
        switch state.dayPlannerStatus() {
        case .notStarted: "Start my day"
        case .running, .paused: "Update my day"
        case .ended: "Resume my day"
        case .elsewhere: "Run it here"
        }
    }

    /// Where the planner stands, and what can be done to it from here: a
    /// running day paused or ended, a paused one resumed. Starting and
    /// resuming are the footer's.
    @ViewBuilder
    private var statusSection: some View {
        let status = state.dayPlannerStatus()
        let line: String? = switch status {
        case .notStarted:
            !state.startingPlannerTurnsItOn ? nil
                : state.preferences.runsDayHere ? "Starting turns the day planner on."
                : "Starting runs your day on this \(DeviceKind.current.name)."
        case .elsewhere(let device):
            "Running on your \(device). Run it here to take it over."
        default:
            DayPlannerStatusRow.detail(status) + "."
        }
        if let line {
            FlowLayout(spacing: 10) {
                Text(line)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: Theme.controlHeight)
                switch status {
                case .running:
                    PilotPauseMenu(state: state)
                    ChipButton(label: "End my day") { state.endDay() }
                case .paused:
                    ChipButton(label: "Resume") { state.resumePilot() }
                    ChipButton(label: "End my day") { state.endDay() }
                default:
                    EmptyView()
                }
            }
            .padding(.bottom, 20)
        }
    }

    /// Internal (not private) so snapshots can render it directly — the
    /// sheet's ScrollView draws blank under ImageRenderer.
    var content: some View {
        let plan = state.previewPlan(for: choice, endMinute: endMinute, setup: setup)
        return VStack(alignment: .leading, spacing: 0) {
            statusSection

            VStack(alignment: .leading, spacing: 12) {
                finishRow
                lunchRow
                workoutRow
            }
            .padding(.bottom, 24)
            ForEach(plan.notes) { note in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.statusWarn)
                    Text(note.text)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.bottom, 12)
            }

            skippedSection

            if plan.blocks.isEmpty {
                Text("Nothing left to plan today.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textSecondary)
            } else {
                // The Day page's timeline: blocks sized by their length, and
                // the time between them one spacer saying how long it's free.
                VStack(alignment: .leading, spacing: DayTimelineLayout.rowSpacing) {
                    ForEach(DayTimelineLayout.rows(items: plan.blocks.map(DayListItem.planned),
                                                   now: Date())) { row in
                        planRow(row)
                            .frame(height: DayTimelineLayout.height(of: row))
                    }
                }
            }
        }
    }

    /// When today finishes: the ideal day's end until you change it, and a
    /// way back to that once you have.
    private var finishRow: some View {
        let usual = state.template(for: choice.dayType).endMinute
        return labeledRow("Finish by") {
            TimeOfDayField(minute: Binding(
                get: { endMinute ?? usual },
                set: { endMinute = $0 == usual ? nil : $0 }
            ))
            .accessibilityLabel("Finish today by")
            if let endMinute, endMinute != usual {
                ChipButton(label: "Usual, \(TimeFormatting.compactClock(minutesFromMidnight: usual))") {
                    self.endMinute = nil
                }
            }
        }
    }

    /// A setting's name on the left, in a column of its own so the controls
    /// line up, and its controls beside it.
    private func labeledRow<Controls: View>(_ label: String,
                                            @ViewBuilder controls: () -> Controls) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text(label)
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: Self.labelWidth, alignment: .leading)
            FlowLayout(spacing: 10) { controls() }
        }
    }

    static let labelWidth: CGFloat = 68

    /// Today's events the plan leaves out, and why — collapsed to a line
    /// until asked, and each one teachable when its reason is only a guess.
    @ViewBuilder
    private var skippedSection: some View {
        let skipped = state.calendarService.skippedToday.filter { $0.end > Date() }
        if !skipped.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    showsSkipped.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: showsSkipped ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                        Text("\(skipped.count) event\(skipped.count == 1 ? "" : "s") left out of the plan")
                            .font(.system(size: 15))
                    }
                    .foregroundStyle(Theme.textSecondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showsSkipped {
                    ForEach(skipped) { event in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: DayLayout.iconGap) {
                                Text(TimeFormatting.compactRange(from: event.start, to: event.end))
                                    .font(.system(size: 15))
                                    .foregroundStyle(Theme.textPrimary)
                                Text(event.title)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                if event.isTeachable {
                                    Menu {
                                        Section("Count “\(event.title)” as") {
                                            ForEach(CalendarEventKind.allCases.filter { $0 != .ignored }, id: \.self) { kind in
                                                Button(kind.label) {
                                                    state.calendarService.teach(kind, forTitle: event.title)
                                                    state.refreshPlan()
                                                }
                                            }
                                        }
                                    } label: {
                                        MenuChipLabel(text: "Count it")
                                    }
                                    .menuChipStyle()
                                }
                            }
                            Text(event.isTeachable ? event.reason
                                 : event.reason + " Change that in Settings → Calendar.")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .padding(.bottom, 20)
        }
    }

    /// No workout today, or one just before or just after lunch — one
    /// control, its three answers side by side — and when it starts.
    private var workoutRow: some View {
        labeledRow("Workout") {
            HStack(spacing: 2) {
                ForEach(DaySetup.Workout.allCases) { option in
                    let selected = setup.workout == option
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) { setup.setWorkout(option) }
                    } label: {
                        Text(option.segmentLabel)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(selected ? Theme.onFill : Theme.textPrimary)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 9)
                            .frame(height: Theme.controlHeight - 6)
                            .background(Capsule().fill(selected ? Theme.accent : .clear))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                }
            }
            .padding(3)
            .background(Capsule().fill(Theme.control))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Workout")
            if setup.workout != .none {
                TimeOfDayField(minute: Binding(
                    get: { setup.workoutMinute },
                    set: { setup.setWorkoutMinute($0) }
                ))
                .accessibilityLabel("Workout at")
            }
        }
    }

    /// When lunch starts, and the way back to the ideal day's lunch and
    /// workout once either has moved.
    private var lunchRow: some View {
        let usual = state.usualSetup(for: choice.dayType)
        return labeledRow("Lunch") {
            TimeOfDayField(minute: Binding(
                get: { setup.lunchMinute },
                set: { setup.setLunchMinute($0) }
            ))
            .accessibilityLabel("Lunch at")
            if setup != usual {
                ChipButton(label: "Usual times") { setup = usual }
            }
        }
    }

    @ViewBuilder
    private func planRow(_ row: DayTimelineRow) -> some View {
        switch row.kind {
        case .gap(let isFuture): DayGapRow(row: row, isFuture: isFuture)
        case .now: DayNowLine(now: row.start)
        case .item(.planned(let block)):
            if block.source == .calendar {
                teachMenu(block, row: row)
            } else {
                planBlock(block, row: row)
            }
        case .item: EmptyView()
        }
    }

    /// A calendar event's block opens what it could be, so a wrong guess is
    /// put right once for every event with that title.
    private func teachMenu(_ block: PlannedBlock, row: DayTimelineRow) -> some View {
        Menu {
            Section("Always treat “\(block.title)” as") {
                ForEach(CalendarEventKind.allCases, id: \.self) { kind in
                    Button {
                        state.calendarService.teach(kind, forTitle: block.title)
                    } label: {
                        if kind == block.eventKind {
                            Label(kind.label, systemImage: "checkmark")
                        } else {
                            Text(kind.label)
                        }
                    }
                }
            }
        } label: {
            planBlock(block, row: row)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .frame(maxWidth: .infinity)
        .help("What is this event?")
    }

    /// Drawn in full rather than faded as the Day page draws what's still to
    /// come: here the plan is the whole of what's on the page. An event says
    /// what it was taken for, which its menu changes.
    private func planBlock(_ block: PlannedBlock, row: DayTimelineRow) -> some View {
        DayBlock(planned: block,
                 name: block.source == .calendar
                     ? "\(block.title) · \(block.eventKind?.label.lowercased() ?? "event")"
                     : block.title,
                 row: row, types: state.sessionTypeStore, style: .done)
    }
}

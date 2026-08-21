import AppKit
import SwiftUI

struct RadialClockView: View {
    @Bindable var state: AppState
    @State private var selectedEventID: String?
    @State private var showingNewSession = false
    @State private var editingEntryID: UUID?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let events = ClockTimeline.events(for: state, at: timeline.date)
            let selectedEvent = events.first { $0.id == selectedEventID }
            let dial = dayDial(events: events)

            GeometryReader { outer in
                let isCompact = outer.size.width < Constants.UI.compactLayoutWidth

                VStack(spacing: 0) {
                    clockToolbar(date: timeline.date, compact: isCompact)

                    GeometryReader { proxy in
                        if isCompact {
                            compactLayout(proxy: proxy, dial: dial, date: timeline.date,
                                          events: events, selectedEvent: selectedEvent)
                        } else {
                            regularLayout(proxy: proxy, dial: dial, date: timeline.date,
                                          events: events, selectedEvent: selectedEvent)
                        }
                    }
                }
            }
        }
        .background(clockBackground.ignoresSafeArea())
        .sheet(isPresented: $showingNewSession) {
            RadialSessionSetupView(state: state) {
                showingNewSession = false
                selectedEventID = nil
            }
            .frame(width: 500)
        }
        .sheet(isPresented: Binding(
            get: { editingEntryID != nil },
            set: { if !$0 { editingEntryID = nil } }
        )) {
            if let id = editingEntryID,
               let entry = state.daySchedule?.entries.first(where: { $0.id == id }) {
                RadialScheduleEntryEditor(state: state, entry: entry) {
                    editingEntryID = nil
                    selectedEventID = nil
                }
                .frame(width: 430)
            }
        }
    }

    // MARK: - Day window

    /// The dial spans the configured work day, stretched to include any session
    /// or event that starts before it or ends after it.
    private func dayDial(events: [ClockEvent]) -> ClockDial {
        var start = state.workdayStartMinutes
        var end = state.workdayEndMinutes
        for event in events {
            let eventStart = Int(ClockDial.minuteOfDay(event.startTime).rounded(.down))
            let eventEnd = Int(ClockDial.minuteOfDay(event.endTime).rounded(.up))
            if eventEnd > eventStart {
                start = min(start, eventStart)
                end = max(end, eventEnd)
            }
        }
        start = max(0, start)
        end = min(24 * 60, max(end, start + 60))
        return ClockDial(startMinutes: start, endMinutes: end)
    }

    // MARK: - Layouts

    /// Wide layout: the clock fills the space with the session/event details
    /// overlaid in its center.
    private func regularLayout(
        proxy: GeometryProxy, dial: ClockDial, date: Date,
        events: [ClockEvent], selectedEvent: ClockEvent?
    ) -> some View {
        let diameter = max(420, min(proxy.size.width - 32, proxy.size.height - 20))
        return ZStack {
            ClockFace(date: date, diameter: diameter, dial: dial)

            ClockEventArcs(
                events: events, date: date, diameter: diameter, dial: dial,
                selectedEventID: $selectedEventID
            )

            ClockCenterPanel(
                state: state, date: date, events: events,
                selectedEvent: selectedEvent, diameter: diameter,
                onCloseSelection: { selectedEventID = nil },
                onNewSession: { showingNewSession = true },
                onEditEntry: { editingEntryID = $0 }
            )
        }
        .frame(width: diameter, height: diameter)
        .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
    }

    /// Narrow / mobile layout: the clock sits at the top (with the time in its
    /// center) and the session/event details stack in a scroll view beneath it.
    private func compactLayout(
        proxy: GeometryProxy, dial: ClockDial, date: Date,
        events: [ClockEvent], selectedEvent: ClockEvent?
    ) -> some View {
        let diameter = min(proxy.size.width - 24, proxy.size.height * 0.5)
        let nextEvent = events.first { $0.kind != .completed && $0.kind != .active && $0.startTime > date }

        return VStack(spacing: 14) {
            ZStack {
                ClockFace(date: date, diameter: diameter, dial: dial)
                ClockEventArcs(
                    events: events, date: date, diameter: diameter, dial: dial,
                    selectedEventID: $selectedEventID
                )
                Text(date.formatted(.dateTime.hour().minute()))
                    .font(.system(size: min(38, diameter * 0.12), weight: .light, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
            .frame(width: diameter, height: diameter)
            .padding(.top, 6)

            ScrollView {
                VStack(spacing: 11) {
                    ClockSessionCard(
                        state: state, selectedEvent: selectedEvent, nextEvent: nextEvent,
                        onCloseSelection: { selectedEventID = nil },
                        onNewSession: { showingNewSession = true },
                        onEditEntry: { editingEntryID = $0 }
                    )

                    if selectedEvent == nil, state.activeSession != nil, let nextEvent {
                        ClockUpcomingRow(event: nextEvent)
                    }
                }
                .frame(maxWidth: 440)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
                .animation(.easeInOut(duration: 0.18), value: selectedEvent?.id)
                .animation(.easeInOut(duration: 0.18), value: state.currentScreen)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func clockToolbar(date: Date, compact: Bool) -> some View {
        ZStack {
            // Centered date only when there's room for it; on narrow widths it
            // would collide with the controls, so it's dropped.
            if !compact {
                Text(date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()).uppercased())
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .tracking(2.4)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                if compact {
                    Text(date.formatted(.dateTime.month(.abbreviated).day()).uppercased())
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .tracking(1.5)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if state.autoModeEnabled {
                    Button {
                        state.generateDaySchedule()
                        selectedEventID = nil
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Regenerate today's schedule")
                }

                Button {
                    state.currentScreen = .settings
                } label: {
                    Image(systemName: "gearshape")
                }
                .help("Settings")
            }
            .buttonStyle(ClockToolbarButtonStyle())
        }
        .padding(.horizontal, 20)
        .frame(height: 46)
    }

    // MARK: - Manual / Hybrid / Auto mode toggle

    private var modeToggle: some View {
        HStack(spacing: 2) {
            ForEach(DayMode.allCases, id: \.self) { mode in
                modeSegment(mode: mode)
            }
        }
        .padding(2)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.secondary.opacity(0.15))
        }
    }

    private func modeSegment(mode: DayMode) -> some View {
        let active = state.dayMode == mode
        return Button {
            setMode(mode)
        } label: {
            Text(mode.label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(active ? Color.primary : Color.secondary)
                .frame(height: 26)
                .padding(.horizontal, 10)
                .background(active ? Color.secondary.opacity(0.18) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .help(mode.detail)
    }

    private func setMode(_ mode: DayMode) {
        state.setDayMode(mode)
        selectedEventID = nil
    }

    @Environment(\.colorScheme) private var colorScheme

    private var clockBackground: some View {
        RadialGradient(
            colors: colorScheme == .dark
                ? [Color(white: 0.09), Color(white: 0.035)]
                : [Color(nsColor: .windowBackgroundColor), Color.primary.opacity(0.045)],
            center: .center,
            startRadius: 20,
            endRadius: 620
        )
    }
}

private struct ClockToolbarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 30, height: 30)
            .background(Color.secondary.opacity(configuration.isPressed ? 0.18 : 0.08))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.secondary.opacity(0.15))
            }
    }
}

private struct ClockSelectionButtonStyle: ButtonStyle {
    let selected: Bool
    var tint: Color = .accentColor

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(selected ? tint.opacity(configuration.isPressed ? 0.72 : 0.9) : Color.secondary.opacity(configuration.isPressed ? 0.16 : 0.08))
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(selected ? tint.opacity(0.8) : Color.secondary.opacity(0.2))
            }
    }
}

private enum ClockLayout {
    /// Radius (as a fraction of diameter) of the ring Cadence sessions ride on.
    /// Kept close to the outer tick ring so the gap doesn't balloon on medium
    /// screens.
    static let eventRadiusFraction: CGFloat = 0.41
    /// Radius of the outer tick ring, current-time dot, and sun/moon endpoints.
    static let outerRadiusFraction: CGFloat = 0.47
    /// Radius the hour numbers sit at — in the tick band so each hour number
    /// reads as replacing the tick it stands in for.
    static let hourNumberRadiusFraction: CGFloat = 0.462
}

private struct ClockFace: View {
    let date: Date
    let diameter: CGFloat
    let dial: ClockDial

    var body: some View {
        ZStack {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let outerRadius = diameter * ClockLayout.outerRadiusFraction

                // Quarter-hour marks on the absolute :15/:30/:45 grid so they
                // line up with the hour numbers — small dots on the number ring.
                // Whole hours show a number (see HourMarker) in place of a dot.
                let dotRadius: CGFloat = 1.6
                let dotRingRadius = diameter * ClockLayout.hourNumberRadiusFraction
                var minute = Int(ceil(Double(dial.startMinutes) / 15) * 15)
                while minute <= dial.endMinutes {
                    if minute % 60 != 0 {
                        let fraction = dial.clampedFraction(forMinute: Double(minute))
                        let p = ClockDial.point(fraction: fraction, radius: dotRingRadius, center: center)
                        context.fill(
                            Path(ellipseIn: CGRect(
                                x: p.x - dotRadius, y: p.y - dotRadius,
                                width: dotRadius * 2, height: dotRadius * 2
                            )),
                            with: .color(Color.secondary.opacity(0.16))
                        )
                    }
                    minute += 15
                }

                // Current time marked by a thick white radial line bridging the
                // event circle and the number/tick ring (only while within the day).
                if let nowFraction = dial.fraction(for: date) {
                    let lineInner = diameter * ClockLayout.eventRadiusFraction + 10
                    let outer = ClockDial.point(fraction: nowFraction, radius: outerRadius, center: center)
                    let inner = ClockDial.point(fraction: nowFraction, radius: lineInner, center: center)
                    var line = Path()
                    line.move(to: inner)
                    line.addLine(to: outer)
                    context.stroke(line, with: .color(.white), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                }
            }

            // Hour numbers strictly inside the day window (endpoints get sun/moon).
            ForEach(hourMarks, id: \.self) { minute in
                HourMarker(minute: minute, dial: dial, diameter: diameter)
            }

            // Sun at day start, moon at day end — sitting either side of the
            // small off-hours gap at the top of the ring.
            DialEndpointIcon(symbol: "sun.max.fill", tint: .orange, fraction: 0, diameter: diameter)
            DialEndpointIcon(symbol: "moon.fill", tint: .indigo, fraction: dial.activeSpan, diameter: diameter)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }

    /// Whole-hour minute marks strictly inside the day window.
    private var hourMarks: [Int] {
        let firstHour = Int(ceil(Double(dial.startMinutes) / 60))
        let lastHour = Int(floor(Double(dial.endMinutes) / 60))
        guard firstHour <= lastHour else { return [] }
        return (firstHour...lastHour).map { $0 * 60 }.filter {
            $0 != dial.startMinutes && $0 != dial.endMinutes
        }
    }
}

private struct HourMarker: View {
    let minute: Int
    let dial: ClockDial
    let diameter: CGFloat

    private var displayHour: Int {
        let normalized = (minute / 60) % 12
        return normalized == 0 ? 12 : normalized
    }

    var body: some View {
        let center = CGPoint(x: diameter / 2, y: diameter / 2)
        let point = ClockDial.point(
            fraction: dial.fraction(forMinute: Double(minute)) ?? 0,
            radius: diameter * ClockLayout.hourNumberRadiusFraction,
            center: center
        )

        Text("\(displayHour)")
            .font(.system(size: 14, weight: .regular, design: .rounded))
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .position(point)
    }
}

private struct DialEndpointIcon: View {
    let symbol: String
    let tint: Color
    let fraction: Double
    let diameter: CGFloat

    var body: some View {
        let center = CGPoint(x: diameter / 2, y: diameter / 2)
        let point = ClockDial.point(
            fraction: fraction,
            radius: diameter * ClockLayout.outerRadiusFraction,
            center: center
        )
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(tint)
            .position(point)
            .accessibilityHidden(true)
    }
}

private struct ClockEventArcs: View {
    let events: [ClockEvent]
    let date: Date
    let diameter: CGFloat
    let dial: ClockDial
    @Binding var selectedEventID: String?

    private var radius: CGFloat { diameter * ClockLayout.eventRadiusFraction }

    var body: some View {
        ZStack {
            // Only Cadence sessions ride the ring; calendar events are not drawn.
            ForEach(arcs, id: \.event.id) { arc in
                eventArc(arc)
            }
        }
        .frame(width: diameter, height: diameter)
    }

    private struct EventArc {
        let event: ClockEvent
        let start: Double
        let end: Double
        /// Whether each edge is free (no neighbour abutting it) and can be rounded.
        let roundStart: Bool
        let roundEnd: Bool
    }

    /// Each event mapped to its *true* time position on the ring. Every arc lines
    /// up with the hour markers and the current-time dot. Edges that abut a
    /// neighbour are left flat so sessions touch exactly; free edges get rounded.
    private var arcs: [EventArc] {
        struct Raw { let event: ClockEvent; let startMin: Double; let endMin: Double; let start: Double; let end: Double }
        let raws: [Raw] = events
            .filter { $0.kind != .calendar }
            .compactMap { event in
                let startMin = ClockDial.minuteOfDay(event.startTime)
                var endMin = ClockDial.minuteOfDay(event.endTime)
                if endMin <= startMin { endMin = startMin + 1 }
                guard dial.intersectsDay(startMinute: startMin, endMinute: endMin) else { return nil }
                let start = dial.clampedFraction(forMinute: startMin)
                let end = dial.clampedFraction(forMinute: endMin)
                guard end > start else { return nil }
                return Raw(event: event, startMin: startMin, endMin: endMin, start: start, end: end)
            }

        // A corner only stays square when another session butts against it on the
        // *outer* side (before a start, after an end) or overlaps it. That keeps
        // internal junctions of a chain flat while still rounding the far ends —
        // we only fall back to straight when there's genuinely no room to round.
        let roundTolerance = Double(30 / (radius * 2 * .pi))
        func startBumped(_ b: Raw) -> Bool {
            raws.contains { o in
                o.event.id != b.event.id
                    && o.start <= b.start
                    && o.end >= b.start - roundTolerance
            }
        }
        func endBumped(_ b: Raw) -> Bool {
            raws.contains { o in
                o.event.id != b.event.id
                    && o.end >= b.end
                    && o.start <= b.end + roundTolerance
            }
        }
        return raws.map { raw in
            EventArc(
                event: raw.event,
                start: raw.start,
                end: raw.end,
                roundStart: !startBumped(raw),
                roundEnd: !endBumped(raw)
            )
        }
    }

    private func eventArc(_ arc: EventArc) -> some View {
        let event = arc.event
        let start = arc.start
        let end = arc.end
        let selected = selectedEventID == event.id
        let lineWidth: CGFloat = selected ? 16 : 12
        // Two-colour ring: amber for focus / meeting focus, purple for everything else.
        let color = event.isFocus ? Color.eventFocus : Color.eventOther
        let center = CGPoint(x: radius, y: radius)

        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                selectedEventID = selected ? nil : event.id
            }
        } label: {
            ZStack {
                // Base arc with flat ends at the exact time boundaries.
                Circle()
                    .trim(from: start, to: end)
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                    .rotationEffect(.degrees(-90))

                // Round only the free ends, by capping them with a disc.
                if arc.roundStart {
                    Circle().fill(color)
                        .frame(width: lineWidth, height: lineWidth)
                        .position(ClockDial.point(fraction: start, radius: radius, center: center))
                }
                if arc.roundEnd {
                    Circle().fill(color)
                        .frame(width: lineWidth, height: lineWidth)
                        .position(ClockDial.point(fraction: end, radius: radius, center: center))
                }
            }
            .frame(width: radius * 2, height: radius * 2)
            .shadow(color: selected ? color.opacity(0.65) : .clear, radius: 8)
        }
        .buttonStyle(.plain)
        .contentShape(
            Circle()
                .trim(from: start, to: end)
                .rotation(.degrees(-90))
                .stroke(lineWidth: max(24, lineWidth))
        )
        .help("\(event.title), \(event.startTime.formatted(date: .omitted, time: .shortened))–\(event.endTime.formatted(date: .omitted, time: .shortened))")
        .accessibilityLabel("\(event.kind.accessibilityLabel): \(event.title)")
        .accessibilityValue("\(event.startTime.formatted(date: .omitted, time: .shortened)) to \(event.endTime.formatted(date: .omitted, time: .shortened))")
    }
}

private extension Color {
    /// Amber — focus / meeting-focus sessions on the clock ring (#E5A000).
    static let eventFocus = Color(red: 229 / 255, green: 160 / 255, blue: 0 / 255)
    /// Purple — all other session types on the clock ring (#9049D4).
    static let eventOther = Color(red: 144 / 255, green: 73 / 255, blue: 212 / 255)
}

private struct ClockCenterPanel: View {
    @Bindable var state: AppState
    let date: Date
    let events: [ClockEvent]
    let selectedEvent: ClockEvent?
    let diameter: CGFloat
    let onCloseSelection: () -> Void
    let onNewSession: () -> Void
    let onEditEntry: (UUID) -> Void

    private var nextEvent: ClockEvent? {
        events.first { $0.kind != .completed && $0.kind != .active && $0.startTime > date }
    }

    var body: some View {
        VStack(spacing: 11) {
            Text(date.formatted(.dateTime.hour().minute()))
                .font(.system(size: min(44, diameter * 0.067), weight: .light, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)

            ClockSessionCard(
                state: state,
                selectedEvent: selectedEvent,
                nextEvent: nextEvent,
                onCloseSelection: onCloseSelection,
                onNewSession: onNewSession,
                onEditEntry: onEditEntry
            )

            if selectedEvent == nil,
               state.activeSession != nil,
               let nextEvent {
                ClockUpcomingRow(event: nextEvent)
            }
        }
        .frame(width: min(370, diameter * 0.55))
        .animation(.easeInOut(duration: 0.18), value: selectedEvent?.id)
        .animation(.easeInOut(duration: 0.18), value: state.currentScreen)
    }
}

/// Picks the right session/event card for the current state. Shared by the
/// wide (centered) and compact (stacked) layouts.
private struct ClockSessionCard: View {
    @Bindable var state: AppState
    let selectedEvent: ClockEvent?
    let nextEvent: ClockEvent?
    let onCloseSelection: () -> Void
    let onNewSession: () -> Void
    let onEditEntry: (UUID) -> Void

    @ViewBuilder
    var body: some View {
        if state.currentScreen == .posturePrompt {
            ClockPosturePrompt(state: state)
        } else if state.currentScreen == .idleNudge {
            ClockIdlePrompt(state: state, onNewSession: onNewSession)
        } else if state.isExtending {
            ClockExtensionCard(state: state)
        } else if state.isSessionComplete {
            ClockCompletionCard(state: state)
        } else if let selectedEvent {
            ClockSelectedEventCard(
                state: state,
                event: selectedEvent,
                onClose: onCloseSelection,
                onEditEntry: onEditEntry
            )
        } else if state.activeSession != nil {
            ClockActiveSessionCard(state: state)
        } else {
            ClockIdleCard(state: state, nextEvent: nextEvent, onNewSession: onNewSession)
        }
    }
}

private struct ClockActiveSessionCard: View {
    @Bindable var state: AppState

    private var config: SessionTypeConfig? {
        state.activeSession.flatMap { state.sessionTypeStore.config(for: $0.typeId) }
    }

    private var isMeeting: Bool { state.activeSession?.typeId == "meeting" }

    private var color: Color {
        config?.color ?? (state.activeSession?.typeId == "meeting" ? .cyan : .blue)
    }

    private var title: String {
        guard let session = state.activeSession else { return "Session" }
        if session.typeId == "meeting" {
            return state.waitingForEvent?.eventTitle ?? "Meeting"
        }
        return config?.name ?? session.typeId.capitalized
    }

    private var progress: Double {
        guard let session = state.activeSession, session.totalDuration > 0 else { return 0 }
        return min(1, max(0, 1 - state.timerEngine.remaining / session.totalDuration))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                Text(state.timerEngine.isPaused ? "PAUSED" : "NOW")
                    .font(.caption2.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(color)
                Spacer()
                Text(state.timerEngine.isPaused ? TimeFormatting.mmss(state.timerEngine.remaining) : "ends in \(TimeFormatting.mmss(state.timerEngine.remaining))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Text(title)
                .font(.title3.weight(.semibold))
                .lineLimit(1)

            ProgressView(value: progress)
                .tint(color)

            HStack(spacing: 6) {
                Button {
                    state.timerEngine.isPaused ? state.resumeSession() : state.pauseSession()
                } label: {
                    Label(state.timerEngine.isPaused ? "Resume" : "Pause", systemImage: state.timerEngine.isPaused ? "play.fill" : "pause.fill")
                }

                Button("+5 min") {
                    state.addFiveMinutes()
                }

                if showSitStand {
                    Button("Switch") {
                        state.sitStandManager.toggle()
                    }
                }

                Button("Break") {
                    state.takeBreak()
                }

                Button("End", role: .destructive) {
                    state.endSession()
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            // Sit/stand data in a single compact row to save vertical space.
            if showSitStand {
                sitStandStats
            }
        }
        .clockCard()
    }

    private var showSitStand: Bool {
        (config?.sitStandEnabled == true || isMeeting) && state.sitStandManager.isActive
    }

    private var sitStandStats: some View {
        let manager = state.sitStandManager
        return HStack(spacing: 12) {
            HStack(spacing: 4) {
                Text(manager.phaseRemaining > 0 ? TimeFormatting.mmss(manager.phaseRemaining) : "Done")
                    .font(.caption.weight(.semibold).monospacedDigit())
                Text(manager.currentPhase == .sit ? "until stand" : "until sit")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Divider().frame(height: 12)

            HStack(spacing: 4) {
                Image(systemName: "chair.fill").font(.caption2)
                Text(TimeFormatting.mmss(manager.totalSittingSeconds)).font(.caption.monospacedDigit())
            }
            .foregroundStyle(manager.currentPhase == .sit ? .primary : .secondary)

            HStack(spacing: 4) {
                Image(systemName: "figure.stand").font(.caption2)
                Text(TimeFormatting.mmss(manager.totalStandingSeconds)).font(.caption.monospacedDigit())
            }
            .foregroundColor(manager.currentPhase == .stand ? .green : .green.opacity(0.5))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ClockSelectedEventCard: View {
    @Bindable var state: AppState
    let event: ClockEvent
    let onClose: () -> Void
    let onEditEntry: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Circle()
                    .fill(event.color)
                    .frame(width: 8, height: 8)
                Text(event.kind.accessibilityLabel.uppercased())
                    .font(.caption2.weight(.bold))
                    .tracking(1.1)
                    .foregroundStyle(event.color)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Image(systemName: event.icon)
                    .foregroundStyle(event.color)
                Text(event.title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
            }

            Text("\(event.startTime.formatted(date: .omitted, time: .shortened))–\(event.endTime.formatted(date: .omitted, time: .shortened))  ·  \(event.durationMinutes)m")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

            if let entryID = event.scheduleEntryID {
                HStack(spacing: 6) {
                    if event.kind == .planned {
                        Button("Edit") {
                            onEditEntry(entryID)
                        }
                        .buttonStyle(.bordered)
                    }

                    if state.isAutoModeRunning && event.endTime > Date() {
                        Button("Start now") {
                            if event.kind == .calendar {
                                state.startCalendarEventEarly(entryID)
                            } else {
                                state.startScheduledEntry(entryID)
                            }
                            onClose()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .controlSize(.small)
            }
        }
        .clockCard()
    }
}

private struct ClockIdleCard: View {
    @Bindable var state: AppState
    let nextEvent: ClockEvent?
    let onNewSession: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: idleIcon)
                .font(.system(size: 23))
                .foregroundStyle(.secondary)

            Text(title)
                .font(.headline)

            if let nextEvent {
                Text("Next: \(nextEvent.title) at \(nextEvent.startTime.formatted(date: .omitted, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 7) {
                if state.autoModeEnabled {
                    if let schedule = state.daySchedule,
                       !schedule.entries.isEmpty,
                       !state.isAutoModeRunning {
                        Button("Start Day") {
                            state.startDay()
                        }
                        .buttonStyle(.borderedProminent)
                    } else if state.daySchedule?.entries.isEmpty != false {
                        Button("Generate Day") {
                            state.generateDaySchedule()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    Button("New Session", action: onNewSession)
                        .buttonStyle(.bordered)
                } else if state.isHybridMode, let suggestion = state.suggestedNextSession() {
                    Button {
                        state.startSuggestedSession()
                    } label: {
                        Label("Start \(suggestion.config.name)", systemImage: suggestion.config.icon)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(suggestion.config.color)
                    Button("New Session", action: onNewSession)
                        .buttonStyle(.bordered)
                } else {
                    Button("New Session", action: onNewSession)
                        .buttonStyle(.borderedProminent)
                }
            }
            .controlSize(.small)

            if state.isAutoModeRunning {
                Button("Stop Day", role: .destructive) {
                    state.stopAutoMode()
                }
                .buttonStyle(.plain)
                .font(.caption)
            }
        }
        .frame(maxWidth: .infinity)
        .clockCard()
    }

    private var idleIcon: String {
        if state.autoModeEnabled { return "calendar.badge.clock" }
        if state.isHybridMode { return "wand.and.stars" }
        return "timer"
    }

    private var title: String {
        if state.isAutoModeRunning { return "Your day is running" }
        if state.autoModeEnabled && state.daySchedule?.entries.isEmpty == false { return "Your day is ready" }
        if state.isHybridMode { return "Ready when you are" }
        return "No session running"
    }
}

private struct ClockUpcomingRow: View {
    let event: ClockEvent

    var body: some View {
        HStack(spacing: 9) {
            Circle()
                .fill(event.color)
                .frame(width: 7, height: 7)
            Text(event.startTime.formatted(date: .omitted, time: .shortened))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Text(event.title)
                .font(.caption.weight(.medium))
                .lineLimit(1)
            Spacer()
        }
        .clockCard(padding: 10)
    }
}

private struct ClockAllDaySection: View {
    let events: [ClockAllDayEvent]

    var body: some View {
        VStack(spacing: 6) {
            Text("ALL DAY")
                .font(.caption2.weight(.bold))
                .tracking(2)
                .foregroundStyle(.secondary)

            VStack(spacing: 5) {
                ForEach(events) { event in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(event.color)
                            .frame(width: 7, height: 7)
                        Text(event.title)
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                        Spacer()
                    }
                }
            }
            .clockCard(padding: 9)
        }
    }
}

private struct ClockCompletionCard: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 10) {
            Label("Session complete", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .foregroundStyle(.green)

            if let session = state.activeSession {
                Text(session.overtime > 0 ? "+\(TimeFormatting.mmss(session.overtime)) overtime" : "Ready for what’s next?")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(session.overtime > 0 ? .orange : .secondary)
            }

            if state.isHybridMode, let suggestion = state.suggestedNextSession() {
                hybridActions(suggestion: suggestion)
            } else {
                standardActions
            }
        }
        .frame(maxWidth: .infinity)
        .clockCard()
    }

    private func hybridActions(suggestion: (config: SessionTypeConfig, minutes: Int)) -> some View {
        VStack(spacing: 7) {
            Button {
                state.startSuggestedSession()
            } label: {
                Label("Start \(suggestion.config.name) · \(suggestion.minutes)m", systemImage: suggestion.config.icon)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(suggestion.config.color)

            HStack(spacing: 7) {
                Button("Extend") { state.showExtendScreen() }
                    .buttonStyle(.bordered)
                Button("Pick Session") { state.dismissCompletionToManual() }
                    .buttonStyle(.bordered)
                Button("Done") { state.dismissCompletion() }
                    .buttonStyle(.bordered)
            }
            .controlSize(.small)
        }
    }

    private var standardActions: some View {
        HStack(spacing: 7) {
            Button(state.isAutoModeRunning ? "Start Next" : "Finish") {
                state.dismissCompletion()
            }
            .buttonStyle(.borderedProminent)

            Button("Extend") {
                state.showExtendScreen()
            }
            .buttonStyle(.bordered)

            if state.isAutoModeRunning {
                Button("New Session") {
                    state.dismissCompletionToManual()
                }
                .buttonStyle(.bordered)
            }
        }
        .controlSize(.small)
    }
}

private struct ClockExtensionCard: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 10) {
            Text("Extend session")
                .font(.headline)

            HStack(spacing: 6) {
                ForEach([5, 15, 30], id: \.self) { minutes in
                    Button("\(minutes)m") {
                        state.selectPreset(minutes)
                    }
                    .buttonStyle(ClockSelectionButtonStyle(selected: state.durationMinutes == minutes))
                }
            }
            .controlSize(.small)

            HStack(spacing: 7) {
                Button("Cancel") {
                    state.isExtending = false
                }
                .buttonStyle(.bordered)
                Button("Extend") {
                    state.extendSession()
                }
                .buttonStyle(.borderedProminent)
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .clockCard()
    }
}

private struct ClockPosturePrompt: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: state.suggestedPosture.icon)
                .font(.system(size: 26))
                .foregroundStyle(state.suggestedPosture == .stand ? .green : .blue)
            Text("Time to \(state.suggestedPosture.label.lowercased())")
                .font(.headline)
            HStack(spacing: 7) {
                Button("Switch") { state.acceptPostureSwitch() }
                    .buttonStyle(.borderedProminent)
                    .tint(state.suggestedPosture == .stand ? .green : .blue)
                Button("Stay +10m") { state.dismissPosturePrompt() }
                    .buttonStyle(.bordered)
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .clockCard()
    }
}

private struct ClockIdlePrompt: View {
    @Bindable var state: AppState
    let onNewSession: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "bell.badge")
                .font(.system(size: 25))
                .foregroundStyle(.orange)
            Text("No session running")
                .font(.headline)
            Text("You’ve been at your computer for a while.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 7) {
                Button("Start a Session") {
                    state.dismissIdleNudge()
                    onNewSession()
                }
                .buttonStyle(.borderedProminent)
                Button("Not now") { state.dismissIdleNudge() }
                    .buttonStyle(.bordered)
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .clockCard()
    }
}

private struct ClockCardModifier: ViewModifier {
    let padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Color.secondary.opacity(0.2))
            }
    }
}

private extension View {
    func clockCard(padding: CGFloat = 14) -> some View {
        modifier(ClockCardModifier(padding: padding))
    }
}

private struct RadialSessionSetupView: View {
    @Bindable var state: AppState
    let onStarted: () -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var customFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Text("New Session")
                    .font(.title2.weight(.semibold))
                Spacer()
                Button("Cancel") { dismiss() }
            }

            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("DURATION")
                HStack(spacing: 7) {
                    ForEach(Constants.Duration.sessionPresets, id: \.self) { minutes in
                        Button {
                            state.selectPreset(minutes)
                        } label: {
                            Text("\(minutes)")
                                .monospacedDigit()
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(ClockSelectionButtonStyle(selected: state.durationMinutes == minutes && !state.isUntilTimeActive))
                        .frame(maxWidth: .infinity)
                    }
                }

                HStack(spacing: 7) {
                    // Custom minutes — a selectable input that highlights when active.
                    HStack(spacing: 5) {
                        TextField("Custom", text: customMinutes)
                            .textFieldStyle(.plain)
                            .monospacedDigit()
                            .focused($customFocused)
                        Text("min")
                            .foregroundStyle(.secondary)
                    }
                    .font(.system(size: 13))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .modifier(SelectionInputChrome(active: isCustomActive))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        state.enterCustom()
                        customFocused = true
                    }

                    // Until a specific time.
                    HStack(spacing: 6) {
                        Text("Until")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                        DatePicker("", selection: $state.untilTime, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .onChange(of: state.untilTime) { _, _ in state.enterUntilTime() }
                    }
                    .modifier(SelectionInputChrome(active: state.isUntilTimeActive))
                    .contentShape(Rectangle())
                    .onTapGesture { state.enterUntilTime() }
                }

                if let event = state.calendarService.nextEvent,
                   let minutes = state.calendarService.minutesUntilNextEvent {
                    Button {
                        state.enterUntilNextEvent()
                    } label: {
                        HStack {
                            Image(systemName: "calendar")
                            Text("Until \(event.title ?? "next event")")
                                .lineLimit(1)
                            Spacer()
                            Text("\(minutes)m")
                                .monospacedDigit()
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ClockSelectionButtonStyle(selected: state.isUntilNextEventActive))
                }

                if let event = state.calendarService.untilEndOfEvent,
                   let minutes = state.calendarService.minutesUntilEndOfEvent {
                    Button {
                        state.enterUntilEndOfEvent()
                        state.selectedTypeId = "meeting_focus"
                    } label: {
                        HStack {
                            Image(systemName: "calendar.badge.clock")
                            Text("Until end of \(event.title ?? "current event")")
                                .lineLimit(1)
                            Spacer()
                            Text("\(minutes)m")
                                .monospacedDigit()
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ClockSelectionButtonStyle(selected: state.isUntilEndOfEventActive))
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("SESSION TYPE")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                    ForEach(state.sessionTypeStore.orderedTypes) { config in
                        Button {
                            state.selectedTypeId = config.id
                        } label: {
                            Label(config.name, systemImage: config.icon)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(ClockSelectionButtonStyle(selected: state.selectedTypeId == config.id, tint: config.color))
                    }
                }
            }

            Button {
                state.startSession()
                onStarted()
            } label: {
                Text("Start Session")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
            }
            .buttonStyle(.borderedProminent)
            .disabled(state.resolvedDuration() <= 0)
        }
        .padding(28)
        .onAppear {
            applyMeetingDefaultIfNeeded()
            customFocused = false
        }
        // Selecting a preset / "until" option should drop focus out of Custom
        // so it stops showing a text cursor.
        .onChange(of: isCustomActive) { _, active in
            if !active { customFocused = false }
        }
    }

    /// When a meeting is in progress (or starts within 5 minutes), default the
    /// new session to run "until end of meeting" as a Meeting Focus session.
    private func applyMeetingDefaultIfNeeded() {
        guard state.calendarService.currentOrImminentEvent != nil,
              state.calendarService.untilEndOfEvent != nil,
              state.calendarService.durationUntilEndOfEvent != nil else { return }
        state.enterUntilEndOfEvent()
        state.selectedTypeId = "meeting_focus"
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .tracking(1.4)
            .foregroundStyle(.secondary)
    }

    /// Custom minutes is the active duration when no preset / "until" option is.
    private var isCustomActive: Bool {
        state.durationMinutes == nil
            && !state.isUntilTimeActive
            && !state.isUntilNextEventActive
            && !state.isUntilEndOfEventActive
    }

    private var customMinutes: Binding<String> {
        Binding(
            get: { state.customText },
            set: { newValue in
                state.customText = String(newValue.filter(\.isNumber).prefix(3))
                state.enterCustom()
            }
        )
    }
}

/// Pill chrome for the Custom / Until duration inputs so they read like the
/// selectable duration buttons and highlight when they're the active choice.
private struct SelectionInputChrome: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(active ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay {
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(active ? Color.accentColor.opacity(0.9) : Color.secondary.opacity(0.2))
            }
    }
}

private struct RadialScheduleEntryEditor: View {
    @Bindable var state: AppState
    let entry: ScheduleEntry
    let onDone: () -> Void
    @State private var typeID = ""
    @State private var start = Date()
    @State private var end = Date()
    @State private var didLoad = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Edit Scheduled Session")
                .font(.title2.weight(.semibold))

            Picker("Session type", selection: $typeID) {
                ForEach(state.sessionTypeStore.orderedTypes) { config in
                    Label(config.name, systemImage: config.icon).tag(config.id)
                }
            }

            HStack(spacing: 10) {
                DatePicker("Starts", selection: $start, displayedComponents: .hourAndMinute)
                DatePicker("Ends", selection: $end, displayedComponents: .hourAndMinute)
            }

            HStack {
                Button("Cancel", action: onDone)
                    .buttonStyle(.bordered)
                Spacer()
                Button("Save") {
                    state.updateScheduleEntry(id: entry.id, typeId: typeID, start: start, end: end)
                    onDone()
                }
                .buttonStyle(.borderedProminent)
                .disabled(end <= start)
            }
        }
        .padding(28)
        .onAppear {
            guard !didLoad else { return }
            typeID = entry.typeId
            start = entry.startTime
            end = entry.endTime
            didLoad = true
        }
    }
}

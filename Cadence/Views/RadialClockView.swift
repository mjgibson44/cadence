import SwiftUI

struct RadialClockView: View {
    @Bindable var state: AppState
    @State private var selectedEventID: String?
    @State private var showingNewSession = false
    @State private var editingEntryID: UUID?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let events = ClockTimeline.events(for: state, at: timeline.date)
            let allDayEvents = ClockTimeline.allDayEvents(for: state)
            let selectedEvent = events.first { $0.id == selectedEventID }

            VStack(spacing: 0) {
                clockToolbar(date: timeline.date)

                GeometryReader { proxy in
                    let diameter = max(420, min(proxy.size.width - 32, proxy.size.height - 20))

                    ZStack {
                        ClockFace(date: timeline.date, diameter: diameter)

                        ClockEventArcs(
                            events: events,
                            date: timeline.date,
                            diameter: diameter,
                            selectedEventID: $selectedEventID
                        )

                        ClockCenterPanel(
                            state: state,
                            date: timeline.date,
                            events: events,
                            allDayEvents: allDayEvents,
                            selectedEvent: selectedEvent,
                            diameter: diameter,
                            onCloseSelection: { selectedEventID = nil },
                            onNewSession: { showingNewSession = true },
                            onEditEntry: { editingEntryID = $0 }
                        )
                    }
                    .frame(width: diameter, height: diameter)
                    .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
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

    private func clockToolbar(date: Date) -> some View {
        ZStack {
            Text(date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()).uppercased())
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .tracking(2.4)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Spacer()

                Button {
                    showingNewSession = true
                } label: {
                    Image(systemName: "plus")
                }
                .help("New session")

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

private struct ClockFace: View {
    let date: Date
    let diameter: CGFloat

    var body: some View {
        ZStack {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let outerRadius = diameter * 0.48

                for tick in 0..<96 {
                    let isHour = tick.isMultiple(of: 4)
                    let isQuarterDay = tick.isMultiple(of: 24)
                    let outer = ClockGeometry.point(
                        fraction: Double(tick) / 96,
                        radius: outerRadius,
                        center: center
                    )
                    let inner = ClockGeometry.point(
                        fraction: Double(tick) / 96,
                        radius: outerRadius - (isQuarterDay ? 13 : isHour ? 9 : 5),
                        center: center
                    )
                    var path = Path()
                    path.move(to: inner)
                    path.addLine(to: outer)
                    context.stroke(
                        path,
                        with: .color(Color.secondary.opacity(isQuarterDay ? 0.72 : isHour ? 0.48 : 0.22)),
                        lineWidth: isQuarterDay ? 2.4 : isHour ? 1.5 : 1
                    )
                }

                for lane in 0..<5 {
                    let radius = diameter * 0.368 - CGFloat(lane) * 12
                    let rect = CGRect(
                        x: center.x - radius,
                        y: center.y - radius,
                        width: radius * 2,
                        height: radius * 2
                    )
                    context.stroke(
                        Path(ellipseIn: rect),
                        with: .color(Color.secondary.opacity(lane < 2 ? 0.11 : 0.07)),
                        lineWidth: 1
                    )
                }

                let nowFraction = ClockGeometry.fraction(of: date, on: date)
                let handStart = ClockGeometry.point(fraction: nowFraction, radius: diameter * 0.055, center: center)
                let handEnd = ClockGeometry.point(fraction: nowFraction, radius: diameter * 0.392, center: center)
                var hand = Path()
                hand.move(to: handStart)
                hand.addLine(to: handEnd)
                context.stroke(hand, with: .color(.primary.opacity(0.9)), lineWidth: 1.8)

                let dotRect = CGRect(x: handEnd.x - 3.5, y: handEnd.y - 3.5, width: 7, height: 7)
                context.fill(Path(ellipseIn: dotRect), with: .color(.primary))
            }

            ForEach(0..<24, id: \.self) { hour in
                HourMarker(hour: hour, diameter: diameter)
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}

private struct HourMarker: View {
    let hour: Int
    let diameter: CGFloat

    private var displayHour: Int {
        let normalized = hour % 12
        return normalized == 0 ? 12 : normalized
    }

    private var meridiem: String? {
        switch hour {
        case 0: "AM"
        case 6: "AM"
        case 12: "PM"
        case 18: "PM"
        default: nil
        }
    }

    private var isMajor: Bool { hour.isMultiple(of: 6) }

    var body: some View {
        let center = CGPoint(x: diameter / 2, y: diameter / 2)
        let point = ClockGeometry.point(
            fraction: Double(hour) / 24,
            radius: diameter * 0.425,
            center: center
        )

        VStack(spacing: -1) {
            Text("\(displayHour)")
                .font(.system(size: isMajor ? 20 : 13, weight: isMajor ? .semibold : .regular, design: .rounded))
                .foregroundStyle(isMajor ? .primary : .secondary)
                .monospacedDigit()
            if let meridiem {
                Text(meridiem)
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .position(point)
    }
}

private struct ClockEventArcs: View {
    let events: [ClockEvent]
    let date: Date
    let diameter: CGFloat
    @Binding var selectedEventID: String?

    var body: some View {
        ZStack {
            ForEach(ClockTimeline.layouts(for: events)) { layout in
                if let span = ClockGeometry.span(
                    from: layout.event.startTime,
                    to: layout.event.endTime,
                    on: date,
                    minimumFraction: 4.0 / 1_440.0
                ) {
                    eventArc(layout: layout, span: span)
                }
            }
        }
        .frame(width: diameter, height: diameter)
    }

    private func eventArc(layout: ClockEventLayout, span: ClockArcSpan) -> some View {
        let event = layout.event
        let selected = selectedEventID == event.id
        let radius = diameter * 0.368 - CGFloat(layout.lane) * 12
        let lineWidth: CGFloat = selected ? 10 : 7
        let opacity: Double = {
            if event.kind == .completed { return 0.38 }
            if event.kind == .calendar && event.endTime <= date { return 0.34 }
            return 0.92
        }()

        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                selectedEventID = selected ? nil : event.id
            }
        } label: {
            Circle()
                .trim(from: span.start, to: span.end)
                .stroke(
                    event.color,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(90))
                .frame(width: radius * 2, height: radius * 2)
                .shadow(color: selected ? event.color.opacity(0.65) : .clear, radius: 8)
                .opacity(opacity)
        }
        .buttonStyle(.plain)
        .contentShape(
            Circle()
                .trim(from: span.start, to: span.end)
                .rotation(.degrees(90))
                .stroke(lineWidth: 20)
        )
        .help("\(event.title), \(event.startTime.formatted(date: .omitted, time: .shortened))–\(event.endTime.formatted(date: .omitted, time: .shortened))")
        .accessibilityLabel("\(event.kind.accessibilityLabel): \(event.title)")
        .accessibilityValue("\(event.startTime.formatted(date: .omitted, time: .shortened)) to \(event.endTime.formatted(date: .omitted, time: .shortened))")
    }
}

private struct ClockCenterPanel: View {
    @Bindable var state: AppState
    let date: Date
    let events: [ClockEvent]
    let allDayEvents: [ClockAllDayEvent]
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

            centerContent

            if selectedEvent == nil,
               state.activeSession != nil,
               let nextEvent {
                ClockUpcomingRow(event: nextEvent)
            }

            if !allDayEvents.isEmpty && diameter >= 580 {
                ClockAllDaySection(events: Array(allDayEvents.prefix(2)))
            }
        }
        .frame(width: min(370, diameter * 0.55))
        .animation(.easeInOut(duration: 0.18), value: selectedEvent?.id)
        .animation(.easeInOut(duration: 0.18), value: state.currentScreen)
    }

    @ViewBuilder
    private var centerContent: some View {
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

                Button("Break") {
                    state.takeBreak()
                }

                Button("End", role: .destructive) {
                    state.endSession()
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .clockCard()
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
            Image(systemName: state.autoModeEnabled ? "calendar.badge.clock" : "timer")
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
                if state.autoModeEnabled,
                   let schedule = state.daySchedule,
                   !schedule.entries.isEmpty,
                   !state.isAutoModeRunning {
                    Button("Start Day") {
                        state.startDay()
                    }
                    .buttonStyle(.borderedProminent)
                } else if state.autoModeEnabled && state.daySchedule?.entries.isEmpty != false {
                    Button("Generate Day") {
                        state.generateDaySchedule()
                    }
                    .buttonStyle(.borderedProminent)
                }

                if state.autoModeEnabled {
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

    private var title: String {
        if state.isAutoModeRunning { return "Your day is running" }
        if state.autoModeEnabled && state.daySchedule?.entries.isEmpty == false { return "Your day is ready" }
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
        .frame(maxWidth: .infinity)
        .clockCard()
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

                HStack(spacing: 8) {
                    TextField("Custom", text: customMinutes)
                        .textFieldStyle(.roundedBorder)
                        .monospacedDigit()
                        .frame(width: 86)
                        .onTapGesture { state.enterCustom() }

                    Spacer(minLength: 8)

                    DatePicker("Until", selection: $state.untilTime, displayedComponents: .hourAndMinute)
                        .onChange(of: state.untilTime) { _, _ in state.enterUntilTime() }
                        .fixedSize()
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
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .tracking(1.4)
            .foregroundStyle(.secondary)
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

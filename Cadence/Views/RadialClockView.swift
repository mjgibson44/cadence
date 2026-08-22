import AppKit
import SwiftUI

struct RadialClockView: View {
    @Bindable var state: AppState
    @State private var selectedEventID: String?
    @State private var showingNewSession = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let events = ClockTimeline.events(for: state, at: timeline.date)
            let selectedEvent = events.first { $0.id == selectedEventID }
            let dial = ClockDial()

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
    }

    /// The four fixed points of the day drawn on the dial: work start/end on
    /// the outer ring, wake/sleep on the inner ring.
    private var dayMarkers: [DayMarker] {
        [
            DayMarker(id: "workStart", symbol: "briefcase.fill", tint: .secondary,
                      minute: state.workdayStartMinutes, radiusFraction: ClockLayout.markerRadiusFraction),
            DayMarker(id: "workEnd", symbol: "house.fill", tint: .secondary,
                      minute: state.workdayEndMinutes, radiusFraction: ClockLayout.markerRadiusFraction),
            DayMarker(id: "wake", symbol: "sun.max.fill", tint: .orange,
                      minute: state.wakeMinutes, radiusFraction: ClockLayout.markerRadiusFraction),
            DayMarker(id: "sleep", symbol: "moon.fill", tint: .indigo,
                      minute: state.sleepMinutes, radiusFraction: ClockLayout.markerRadiusFraction),
        ]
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
            ClockFace(date: date, diameter: diameter, dial: dial, markers: dayMarkers)

            ClockEventArcs(
                events: events, date: date, diameter: diameter, dial: dial,
                selectedEventID: $selectedEventID
            )

            ClockCenterPanel(
                state: state, date: date, events: events,
                selectedEvent: selectedEvent, diameter: diameter,
                onCloseSelection: { selectedEventID = nil },
                onNewSession: { showingNewSession = true }
            )
        }
        .frame(width: diameter, height: diameter)
        .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
    }

    /// Narrow / mobile layout: the clock and the session/event details stack
    /// vertically and the whole page scrolls as one.
    private func compactLayout(
        proxy: GeometryProxy, dial: ClockDial, date: Date,
        events: [ClockEvent], selectedEvent: ClockEvent?
    ) -> some View {
        // Prioritise filling the width on small screens — the page scrolls, so
        // height isn't a constraint. The small margin keeps the sun/moon icons
        // off the edge.
        let diameter = proxy.size.width - 8
        let nextEvent = events.first { $0.kind != .completed && $0.kind != .active && $0.startTime > date }

        return ScrollView {
            VStack(spacing: 14) {
                ZStack {
                    ClockFace(date: date, diameter: diameter, dial: dial, markers: dayMarkers)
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

                VStack(spacing: 11) {
                    ClockSessionCard(
                        state: state, selectedEvent: selectedEvent, nextEvent: nextEvent,
                        onCloseSelection: { selectedEventID = nil },
                        onNewSession: { showingNewSession = true }
                    )

                    if let suggestion = activeUpNextSuggestion(state, selectedEvent: selectedEvent) {
                        ClockUpNextCard(state: state, suggestion: suggestion)
                    }

                    if let upcoming = upcomingRowEvent(state, selectedEvent: selectedEvent, nextEvent: nextEvent) {
                        ClockUpcomingRow(event: upcoming)
                    }
                }
                .frame(maxWidth: 440)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
                .animation(.easeInOut(duration: 0.18), value: selectedEvent?.id)
                .animation(.easeInOut(duration: 0.18), value: state.currentScreen)
            }
            .frame(maxWidth: .infinity)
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

private enum ClockLayout {
    /// Radius (as a fraction of diameter) of the ring Cadence sessions ride on.
    static let eventRadiusFraction: CGFloat = 0.36
    /// Radius the hour numbers sit at.
    static let hourNumberRadiusFraction: CGFloat = 0.42
    /// Radius of the day markers (work/home, sun/moon), the hour/minute dots, and
    /// the current-time line's outer tip — a ring just outside the numbers.
    static let markerRadiusFraction: CGFloat = 0.475
}

/// A fixed point of the day drawn as an icon on the dial (work-day start/end,
/// wake, sleep).
private struct DayMarker: Identifiable {
    let id: String
    let symbol: String
    let tint: Color
    let minute: Int
    let radiusFraction: CGFloat
}

private struct ClockFace: View {
    let date: Date
    let diameter: CGFloat
    let dial: ClockDial
    let markers: [DayMarker]

    /// Small dials get decluttered: only the 12/3/6/9 numbers are shown (the
    /// rest become a prominent dot) and the minute dots thin out to every 30m.
    private var isCompact: Bool { diameter < 480 }

    /// Which hours get a numeral. On small dials only every 3 hours (12/3/6/9);
    /// on large dials every hour.
    private var labelledHours: [Int] {
        isCompact ? stride(from: 0, through: 21, by: 3).map { $0 * 60 }
                  : stride(from: 0, through: 23, by: 1).map { $0 * 60 }
    }

    var body: some View {
        ZStack {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                // Dots (and the current-time line's tip) share the outer marker
                // ring (sun/moon/work/home), just outside the hour numbers.
                let dotRingRadius = diameter * ClockLayout.markerRadiusFraction
                let dotRadius: CGFloat = min(3.5, max(1.6, diameter * 0.0024))

                func dot(atMinute minute: Int, radius: CGFloat, opacity: Double) {
                    let p = dial.point(fraction: dial.fraction(forMinute: Double(minute)), radius: dotRingRadius, center: center)
                    context.fill(
                        Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)),
                        with: .color(Color.secondary.opacity(opacity))
                    )
                }

                // Minute dots: every 15m on large dials, every 30m on small ones
                // to keep them from looking busy. Skip whole hours (hour dots
                // take those).
                let minuteStep = isCompact ? 30 : 15
                for minute in stride(from: 0, to: 24 * 60, by: minuteStep) where minute % 60 != 0 {
                    dot(atMinute: minute, radius: dotRadius * 0.85, opacity: 0.3)
                }

                // A larger, brighter dot on every hour — unless a day marker icon
                // already sits there, in which case the icon stands in for it.
                let markerMinutes = markers.map(\.minute)
                for hour in 0..<24 {
                    let minute = hour * 60
                    let hasIcon = markerMinutes.contains { abs($0 - minute) <= 25 }
                    if !hasIcon {
                        dot(atMinute: minute, radius: dotRadius * 1.55, opacity: 0.5)
                    }
                }

                // Current time marked by a thick white radial line bridging the
                // event circle and the outer marker/dot ring.
                let nowFraction = dial.fraction(for: date)
                let lineInner = diameter * ClockLayout.eventRadiusFraction + 18
                let outer = dial.point(fraction: nowFraction, radius: dotRingRadius, center: center)
                let inner = dial.point(fraction: nowFraction, radius: lineInner, center: center)
                var line = Path()
                line.move(to: inner)
                line.addLine(to: outer)
                context.stroke(line, with: .color(.white), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            }

            // Hour numbers.
            ForEach(labelledHours, id: \.self) { minute in
                HourMarker(minute: minute, dial: dial, diameter: diameter, compact: isCompact)
            }

            // Day-structure markers: work-day start/end on the outer ring, and
            // wake/sleep on their own inner ring.
            ForEach(markers) { marker in
                DialEndpointIcon(
                    symbol: marker.symbol,
                    tint: marker.tint,
                    fraction: dial.fraction(forMinute: Double(marker.minute)),
                    radiusFraction: marker.radiusFraction,
                    dial: dial,
                    diameter: diameter
                )
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}

private struct HourMarker: View {
    let minute: Int
    let dial: ClockDial
    let diameter: CGFloat
    var compact: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private var displayHour: Int {
        let normalized = (minute / 60) % 12
        return normalized == 0 ? 12 : normalized
    }

    /// The cardinal hours (12 & 6, i.e. midnight/noon and 6am/6pm) get emphasis
    /// and an AM/PM label.
    private var isCardinal: Bool { (minute / 60) % 6 == 0 }

    private var meridiem: String { (minute / 60) % 24 < 12 ? "AM" : "PM" }

    /// Numbers stay legible on small dials and grow on very large ones. Small
    /// dials show fewer numbers, so they can afford to be a bit larger.
    static func fontSize(for diameter: CGFloat, compact: Bool) -> CGFloat {
        compact ? min(30, max(20, diameter * 0.05))
                : min(30, max(14, diameter * 0.02))
    }

    // A background pill matching the clock colour so the current-time line
    // doesn't cut through the digits.
    private var haloColor: Color {
        colorScheme == .dark ? Color(white: 0.05) : Color(nsColor: .windowBackgroundColor)
    }

    var body: some View {
        let center = CGPoint(x: diameter / 2, y: diameter / 2)
        let point = dial.point(
            fraction: dial.fraction(forMinute: Double(minute)),
            radius: diameter * ClockLayout.hourNumberRadiusFraction,
            center: center
        )
        let fontSize = Self.fontSize(for: diameter, compact: compact)

        VStack(spacing: 0) {
            Text("\(displayHour)")
                .font(.system(size: isCardinal ? fontSize : fontSize * 0.8, weight: isCardinal ? .bold : .regular, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isCardinal ? Color.primary : Color.secondary)
            if isCardinal {
                Text(meridiem)
                    .font(.system(size: fontSize * 0.42, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, fontSize * 0.32)
        .padding(.vertical, fontSize * 0.12)
        .background(Capsule().fill(haloColor))
        .position(point)
    }
}

private struct DialEndpointIcon: View {
    let symbol: String
    let tint: Color
    let fraction: Double
    var radiusFraction: CGFloat = ClockLayout.markerRadiusFraction
    let dial: ClockDial
    let diameter: CGFloat

    var body: some View {
        let center = CGPoint(x: diameter / 2, y: diameter / 2)
        let point = dial.point(
            fraction: fraction,
            radius: diameter * radiusFraction,
            center: center
        )
        Image(systemName: symbol)
            .font(.system(size: min(22, max(13, diameter * 0.016)), weight: .medium))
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

    private var radius: CGFloat {
        // On large dials the fractional radius sits comfortably inside the hour
        // numbers. The numbers (~14pt) and arc stroke (~12pt) are fixed sizes,
        // though, so on small dials that gap collapses — cap the radius a fixed
        // distance inside the number ring so the arc never crowds the numbers.
        let numberRing = diameter * ClockLayout.hourNumberRadiusFraction
        let maxRadius = numberRing - 20
        return min(diameter * ClockLayout.eventRadiusFraction, maxRadius)
    }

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
        /// Ring fraction of the start, normalised to `[0, 1)`.
        let start: Double
        /// Ring fraction of the end; may exceed 1 when the session wraps past
        /// the top (noon), in which case drawing splits it into two segments.
        let end: Double
        /// Whether each edge is free (no neighbour abutting it) and can be rounded.
        let roundStart: Bool
        let roundEnd: Bool
    }

    /// Each event mapped to its *true* time position on the fixed 24-hour ring.
    /// Edges that abut a neighbour are left flat so sessions touch exactly; free
    /// edges get rounded. Sessions crossing noon wrap across the top.
    private var arcs: [EventArc] {
        struct Raw { let event: ClockEvent; var startMin: Double; var endMin: Double }
        var raws: [Raw] = events
            .filter { $0.kind != .calendar }
            .compactMap { event in
                let startMin = ClockDial.minuteOfDay(event.startTime)
                var endMin = ClockDial.minuteOfDay(event.endTime)
                if endMin <= startMin { endMin = startMin + 1 }
                return Raw(event: event, startMin: startMin, endMin: endMin)
            }
            .sorted { $0.startMin < $1.startMin }

        // Close small gaps (≤ 5 min) between back-to-back sessions so the ring
        // reads as continuous instead of choppy — snap the two arcs to meet at
        // the gap's midpoint.
        let maxGapMinutes = 5.0
        for i in raws.indices.dropLast() {
            let gap = raws[i + 1].startMin - raws[i].endMin
            if gap > 0, gap <= maxGapMinutes {
                let mid = (raws[i].endMin + raws[i + 1].startMin) / 2
                raws[i].endMin = mid
                raws[i + 1].startMin = mid
            }
        }

        // Rounding + seam decisions are made in minute space so they're immune to
        // the fraction wrap at the top of the dial. A corner stays square when a
        // neighbour butts against it (keeping internal junctions of a chain flat)
        // and same-coloured neighbours overlap slightly so they read as one arc.
        let toleranceMinutes = Double(30 / (radius * 2 * .pi)) * 24 * 60
        let seamOverlap = Double(6 / (radius * 2 * .pi))
        func startBumped(_ b: Raw) -> Bool {
            raws.contains { $0.event.id != b.event.id && $0.startMin <= b.startMin && $0.endMin >= b.startMin - toleranceMinutes }
        }
        func endBumped(_ b: Raw) -> Bool {
            raws.contains { $0.event.id != b.event.id && $0.endMin >= b.endMin && $0.startMin <= b.endMin + toleranceMinutes }
        }
        func touches(_ a: Raw, _ b: Raw) -> Bool { abs(a.endMin - b.startMin) < 0.5 }

        return raws.enumerated().map { index, raw in
            let mergesStart = index > 0
                && touches(raws[index - 1], raw)
                && raws[index - 1].event.isFocus == raw.event.isFocus
            let mergesEnd = index < raws.count - 1
                && touches(raw, raws[index + 1])
                && raws[index + 1].event.isFocus == raw.event.isFocus

            var start = dial.fraction(forMinute: raw.startMin)
            var end = dial.fraction(forMinute: raw.endMin)
            if end <= start { end += 1 } // wraps across the top (noon)
            if mergesStart { start -= seamOverlap }
            if mergesEnd { end += seamOverlap }
            if start < 0 { start += 1; end += 1 } // keep start in [0, 1)

            return EventArc(
                event: raw.event,
                start: start,
                end: end,
                roundStart: !startBumped(raw),
                roundEnd: !endBumped(raw)
            )
        }
    }

    private func eventArc(_ arc: EventArc) -> some View {
        let event = arc.event
        let selected = selectedEventID == event.id
        let lineWidth: CGFloat = selected ? 16 : 12
        // Two-colour ring: amber for focus / meeting focus, purple for everything else.
        let color = event.isFocus ? Color.eventFocus : Color.eventOther
        let center = CGPoint(x: radius, y: radius)
        // A session that crosses noon wraps past the top and is drawn as two
        // segments; everything else is a single segment.
        let segments: [(Double, Double)] = arc.end <= 1
            ? [(arc.start, arc.end)]
            : [(arc.start, 1), (0, arc.end - 1)]
        let capStart = arc.start
        let capEnd = arc.end > 1 ? arc.end - 1 : arc.end

        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                selectedEventID = selected ? nil : event.id
            }
        } label: {
            ZStack {
                // Base arc(s) with flat ends at the exact time boundaries.
                ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                    Circle()
                        .trim(from: seg.0, to: seg.1)
                        .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                }

                // Round only the free ends, by capping them with a disc.
                if arc.roundStart {
                    Circle().fill(color)
                        .frame(width: lineWidth, height: lineWidth)
                        .position(dial.point(fraction: capStart, radius: radius, center: center))
                }
                if arc.roundEnd {
                    Circle().fill(color)
                        .frame(width: lineWidth, height: lineWidth)
                        .position(dial.point(fraction: capEnd, radius: radius, center: center))
                }
            }
            .frame(width: radius * 2, height: radius * 2)
            .shadow(color: selected ? color.opacity(0.65) : .clear, radius: 8)
        }
        .buttonStyle(.plain)
        .contentShape(
            Circle()
                .trim(from: segments[0].0, to: segments[0].1)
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

/// The clock-face colour for a session type: amber for focus / meeting-focus,
/// purple for everything else — matching the two-colour session ring.
private func clockColor(for config: SessionTypeConfig) -> Color {
    isFocusType(typeId: config.id, config: config) ? .eventFocus : .eventOther
}

private struct ClockCenterPanel: View {
    @Bindable var state: AppState
    let date: Date
    let events: [ClockEvent]
    let selectedEvent: ClockEvent?
    let diameter: CGFloat
    let onCloseSelection: () -> Void
    let onNewSession: () -> Void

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
                onNewSession: onNewSession
            )

            if let suggestion = activeUpNextSuggestion(state, selectedEvent: selectedEvent) {
                ClockUpNextCard(state: state, suggestion: suggestion)
            }

            if let upcoming = upcomingRowEvent(state, selectedEvent: selectedEvent, nextEvent: nextEvent) {
                ClockUpcomingRow(event: upcoming)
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

    @ViewBuilder
    var body: some View {
        if state.currentScreen == .posturePrompt {
            ClockPosturePrompt(state: state)
        } else if state.currentScreen == .idleNudge {
            ClockIdlePrompt(state: state, onNewSession: onNewSession)
        } else if state.isExtending {
            ClockExtensionCard(state: state)
        } else if state.isSessionComplete {
            ClockCompletionCard(state: state, onNewSession: onNewSession)
        } else if let selectedEvent {
            ClockSelectedEventCard(
                state: state,
                event: selectedEvent,
                onClose: onCloseSelection
            )
        } else if state.activeSession != nil {
            ClockActiveSessionCard(state: state)
        } else {
            ClockIdleCard(state: state, onNewSession: onNewSession)
        }
    }
}

private struct ClockActiveSessionCard: View {
    @Bindable var state: AppState

    private var config: SessionTypeConfig? {
        state.activeSession.flatMap { state.sessionTypeStore.config(for: $0.typeId) }
    }

    // Match the arc colour used on the clock (see ClockEventArcs), which keys
    // off whether the session is a focus type rather than its config colour.
    private var color: Color {
        guard let session = state.activeSession else { return .eventOther }
        return isFocusType(typeId: session.typeId, config: config) ? .eventFocus : .eventOther
    }

    private var title: String {
        guard let session = state.activeSession else { return "Session" }
        return config?.name ?? session.typeId.capitalized
    }

    private var progress: Double {
        guard let session = state.activeSession, session.totalDuration > 0 else { return 0 }
        return min(1, max(0, 1 - state.timerEngine.remaining / session.totalDuration))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)

                Spacer()

                HStack(spacing: 8) {
                    Text(state.timerEngine.isPaused ? "paused · \(TimeFormatting.mmss(state.timerEngine.remaining))" : "ends in \(TimeFormatting.mmss(state.timerEngine.remaining))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)

                    if showSitStand {
                        Divider().frame(height: 12)

                        HStack(spacing: 4) {
                            Text(state.sitStandManager.phaseRemaining > 0 ? TimeFormatting.mmss(state.sitStandManager.phaseRemaining) : "Done")
                                .font(.caption.monospacedDigit())
                            Text(state.sitStandManager.currentPhase == .sit ? "until stand" : "until sit")
                                .font(.caption)
                        }
                        .foregroundStyle(.secondary)
                    }
                }
                .fixedSize()
            }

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
                    Button {
                        state.sitStandManager.toggle()
                    } label: {
                        Label("Switch", systemImage: state.sitStandManager.currentPhase.next.icon)
                    }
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

    private var showSitStand: Bool {
        config?.sitStandEnabled == true && state.sitStandManager.isActive
    }
}

private struct ClockSelectedEventCard: View {
    @Bindable var state: AppState
    let event: ClockEvent
    let onClose: () -> Void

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
        }
        .clockCard()
    }
}

private struct ClockIdleCard: View {
    @Bindable var state: AppState
    let onNewSession: () -> Void

    private var suggestion: SessionSuggestion? { state.suggestedNextSession() }

    var body: some View {
        let suggestion = self.suggestion
        return VStack(spacing: 10) {
            Image(systemName: "wand.and.stars")
                .font(.system(size: 23))
                .foregroundStyle(.secondary)

            Text("Ready when you are")
                .font(.headline)

            // Why this suggestion — e.g. "It's been 45 min since your last break".
            if let reason = suggestion?.reason {
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 7) {
                if let suggestion {
                    Button {
                        state.startSuggestedSession()
                    } label: {
                        Label("Start \(suggestion.config.name) · \(suggestion.minutes)m", systemImage: suggestion.config.icon)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(clockColor(for: suggestion.config))
                    Button("New Session", action: onNewSession)
                        .buttonStyle(.bordered)
                } else {
                    Button("New Session", action: onNewSession)
                        .buttonStyle(.borderedProminent)
                }
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .clockCard()
    }
}

/// The next calendar event to show as its own card beneath the primary (idle
/// or active) card, or nil when it shouldn't appear: during transient
/// prompts/overlays, when an event is selected, or when the active session is a
/// Meeting Focus already running through that event.
private func upcomingRowEvent(_ state: AppState, selectedEvent: ClockEvent?, nextEvent: ClockEvent?) -> ClockEvent? {
    guard selectedEvent == nil,
          state.currentScreen == .starting || state.currentScreen == .active,
          !state.isExtending,
          !state.isSessionComplete,
          let nextEvent else { return nil }
    if let session = state.activeSession,
       session.typeId == "meeting_focus",
       nextEvent.startTime < session.targetEndDate {
        return nil
    }
    return nextEvent
}

/// The "up next" suggestion to show beneath the active session card, or nil
/// when the active card isn't what's currently on screen.
private func activeUpNextSuggestion(_ state: AppState, selectedEvent: ClockEvent?) -> SessionSuggestion? {
    guard state.currentScreen == .active,
          !state.isSessionComplete,
          !state.isExtending,
          selectedEvent == nil,
          state.activeSession != nil else { return nil }
    return state.suggestedNextSession()
}

/// What Cadence recommends after the active session — a standalone card
/// beneath it with an action to switch to that session now.
private struct ClockUpNextCard: View {
    @Bindable var state: AppState
    let suggestion: SessionSuggestion

    var body: some View {
        HStack(spacing: 9) {
            Circle()
                .fill(clockColor(for: suggestion.config))
                .frame(width: 7, height: 7)
            Text("Up Next")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("\(suggestion.config.name) · \(suggestion.minutes)m")
                .font(.caption.weight(.medium))
                .lineLimit(1)

            Spacer()

            Button {
                state.startSuggestedSession()
            } label: {
                Label("Start", systemImage: "play.fill")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("End this session and start \(suggestion.config.name) now")
        }
        .clockCard(padding: 10)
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
    let onNewSession: () -> Void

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

            if let suggestion = state.suggestedNextSession() {
                suggestedActions(suggestion: suggestion)
            } else {
                fallbackActions
            }
        }
        .frame(maxWidth: .infinity)
        .clockCard()
    }

    private func suggestedActions(suggestion: SessionSuggestion) -> some View {
        VStack(spacing: 12) {
            // Why this suggestion — e.g. "It's been 45 min since your last break".
            if let reason = suggestion.reason {
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Button {
                state.startSuggestedSession()
            } label: {
                Label("Start \(suggestion.config.name) · \(suggestion.minutes)m", systemImage: suggestion.config.icon)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
            }
            .buttonStyle(.borderedProminent)
            .tint(clockColor(for: suggestion.config))

            HStack(spacing: 12) {
                Button("Extend") { state.showExtendScreen() }
                    .buttonStyle(.bordered)
                Button("Pick Session") {
                    state.dismissCompletion()
                    onNewSession()
                }
                .buttonStyle(.bordered)
                Button("Done") { state.dismissCompletion() }
                    .buttonStyle(.bordered)
            }
            .controlSize(.small)
        }
    }

    private var fallbackActions: some View {
        HStack(spacing: 7) {
            Button("Finish") {
                state.dismissCompletion()
            }
            .buttonStyle(.borderedProminent)

            Button("Extend") {
                state.showExtendScreen()
            }
            .buttonStyle(.bordered)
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
                        .buttonStyle(ClockSelectionButtonStyle(selected: state.selectedTypeId == config.id, tint: clockColor(for: config)))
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
            .tint(startButtonColor)
            .disabled(state.resolvedDuration() <= 0)
        }
        .padding(28)
        .onAppear {
            // Default to the 45-minute preset unless a meeting default applies.
            if !applyMeetingDefaultIfNeeded() {
                state.selectPreset(45)
            }
            // The Custom text field would otherwise grab first-responder focus
            // when the sheet opens, making it look like the active choice and
            // forcing a first click on another option to merely resign this
            // field. Clear focus once the window finishes activating.
            DispatchQueue.main.async { customFocused = false }
        }
        // Selecting a preset / "until" option should drop focus out of Custom
        // so it stops showing a text cursor.
        .onChange(of: isCustomActive) { _, active in
            if !active { customFocused = false }
        }
    }

    /// When a meeting is in progress (or starts within 5 minutes), default the
    /// new session to run "until end of meeting" as a Meeting Focus session.
    /// Returns `true` when the meeting default was applied.
    @discardableResult
    private func applyMeetingDefaultIfNeeded() -> Bool {
        guard state.calendarService.currentOrImminentEvent != nil,
              state.calendarService.untilEndOfEvent != nil,
              state.calendarService.durationUntilEndOfEvent != nil else { return false }
        state.enterUntilEndOfEvent()
        state.selectedTypeId = "meeting_focus"
        return true
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .tracking(1.4)
            .foregroundStyle(.secondary)
    }

    /// Start button takes the clock colour of the selected session type.
    private var startButtonColor: Color {
        guard let config = state.sessionTypeStore.config(for: state.selectedTypeId) else { return .accentColor }
        return clockColor(for: config)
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

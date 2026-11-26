import SwiftUI

/// The running session as one row, like the Music app's mini player: its
/// type in a ring for how far it has got, its name, its clock and whether
/// you're sitting or standing — tap them
/// for the session's own page — then its controls: five minutes off, five
/// on, the desk's next posture, and an X to end it. When the desk wants
/// changing, the posture button lights up and the line under the name says
/// so, with a way to put it off.
///
/// Rides above the bottom buttons on a narrow screen, and between them on a
/// wide one.
struct SessionRow: View {
    let state: AppState
    /// False where it already sits on glass — in the phone's toolbar — so it
    /// isn't glass on glass.
    var drawsGlass = true

    static let height: CGFloat = 54

    var body: some View {
        Group {
            if let session = state.activeSession,
               let config = state.sessionTypeStore.displayConfig(for: session.typeId) {
                row(session: session, config: config)
            }
        }
        .frame(height: Self.height)
        .modifier(OptionalGlass(isOn: drawsGlass))
    }

    private func row(session: Session, config: SessionTypeConfig) -> some View {
        // Reading `remaining` ties the row to the timer's tick.
        let _ = state.timerEngine.remaining
        let clock = sessionClockText(state: state, session: session)
        return HStack(spacing: 6) {
            Button {
                state.activePanel = .activeSession
            } label: {
                HStack(spacing: 10) {
                    ProgressRing(progress: state.isInOvertime ? 1 : session.progress,
                                 color: config.color, icon: config.icon)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(config.name)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        if let prompt = state.posturePrompt {
                            Text("Time to \(prompt == .stand ? "stand up" : "sit down")")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(config.color)
                                .lineLimit(1)
                        } else {
                            // The time first, always whole; the posture's
                            // word goes before it's cut, leaving its icon.
                            ViewThatFits(in: .horizontal) {
                                clockLine(clock, config: config, namesPhase: true)
                                clockLine(clock, config: config, namesPhase: false)
                            }
                        }
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(config.name), \(clock). Open the session.")

            if state.posturePrompt != nil {
                ChipButton(label: "Later") { state.dismissPosturePrompt() }
                    .help("Not now")
            }
            ChipButton(label: "-5") { state.subtractFiveMinutes() }
                .help("Five minutes less")
                .accessibilityLabel("Five minutes less")
                .disabled(state.isInOvertime)
                .opacity(state.isInOvertime ? 0.4 : 1)
            ChipButton(label: "+5") { state.addFiveMinutes() }
                .help("Five minutes more")
                .accessibilityLabel("Five minutes more")
            if config.sitStandEnabled, state.sitStandManager.isActive {
                let next = state.sitStandManager.currentPhase.next
                ChipIconButton(symbol: next.icon, label: next == .stand ? "Stand up" : "Sit down",
                               tint: state.posturePrompt != nil ? config.color : nil) {
                    state.acceptPostureSwitch()
                }
            }
            ChipIconButton(symbol: "xmark", label: "End session") { state.endSession() }
        }
        .padding(.leading, 12)
        .padding(.trailing, 10)
    }

    /// Where the row's ring starts and its X ends, from the foot's edges, as
    /// the solid foot lays it out — 6 points round the row, plus its own
    /// padding — so the tabs and + under it can line up with them.
    static let leadingInset: CGFloat = 6 + 12
    static let trailingInset: CGFloat = 6 + 10

    /// The time left, and which way you're meant to be at the desk — so
    /// it's there at a glance rather than worked out from the button beside
    /// it — as an icon, with its word where there's room.
    private func clockLine(_ clock: String, config: SessionTypeConfig, namesPhase: Bool) -> some View {
        HStack(spacing: 6) {
            Text(clock)
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(state.isInOvertime ? config.color : Theme.textSecondary)
                .fixedSize()
            if config.sitStandEnabled, state.sitStandManager.isActive {
                let phase = state.sitStandManager.currentPhase
                Text("·")
                    .foregroundStyle(Theme.textTertiary)
                Image(systemName: phase.icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityLabel(phase.label)
                if namesPhase {
                    Text(phase.label)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize()
                }
            }
        }
        .lineLimit(1)
    }
}

/// What to start next, when nothing is running: the suggested type in its
/// colour, how long and why, and a Start that begins it — the session row's
/// shape, so the foot of the window always holds the next thing to do.
struct SuggestionRow: View {
    let state: AppState
    let suggestion: SessionSuggestion
    /// False where it already sits on a surface of its own — the Mac's bar.
    var drawsGlass = true

    var body: some View {
        let config = suggestion.config
        HStack(spacing: 10) {
            ZStack {
                Circle().stroke(config.color.opacity(0.35), lineWidth: 3)
                TypeIcon(symbol: config.icon, size: 13)
                    .foregroundStyle(config.color)
            }
            .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text("Up next: \(config.name), \(TimeFormatting.durationLabel(minutes: suggestion.minutes))")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                if let reason = suggestion.reason {
                    Text(reason)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            ChipButton(label: "Start", prominent: true, tint: config.color) {
                state.startSuggestedSession()
            }
            .help("Start \(config.name) for \(TimeFormatting.durationLabel(minutes: suggestion.minutes))")
        }
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .frame(height: SessionRow.height)
        .modifier(OptionalGlass(isOn: drawsGlass))
    }
}

/// The day running on another device: the session row's shape — the
/// session there in a ring for how far it has got, its name, its clock, and
/// where it's running — or, with nothing running there, that its plan is.
/// None of the session's controls, since it's the other device's to change;
/// instead, where this device can run the day, Take over. Tapping the rest
/// shows the day it's part of.
struct ElsewhereRow: View {
    let state: AppState
    /// False where it already sits on a surface of its own — the Mac's bar.
    var drawsGlass = true

    var body: some View {
        // Ticks for its clock, and so it goes once the session there is too
        // far into overtime to still be believed.
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            if let session = state.remoteSession(now: now) {
                row(now: now, session: session)
            } else if let live = state.dayRunElsewhere(now: now), !live.blocks.isEmpty {
                row(now: now, session: nil)
            }
        }
    }

    private var device: DeviceKind { state.remoteLive?.deviceKind ?? .mac }

    @ViewBuilder
    private func row(now: Date, session: Session?) -> some View {
        let config = session.flatMap { state.sessionTypeStore.displayConfig(for: $0.typeId) }
        HStack(spacing: 6) {
            Button {
                state.showDay(now)
            } label: {
                HStack(spacing: 10) {
                    if let session, let config {
                        ProgressRing(progress: Self.progress(of: session, at: now),
                                     color: config.color, icon: config.icon)
                    } else {
                        ZStack {
                            Circle().stroke(Theme.textTertiary.opacity(0.5), lineWidth: 3)
                            Image(systemName: Self.symbol(for: device))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .frame(width: 32, height: 32)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(config?.name ?? "Today’s plan")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            if let session, let config {
                                let isOvertime = now > session.targetEndDate
                                Text(Self.clock(of: session, at: now))
                                    .font(.system(size: 13, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(isOvertime ? config.color : Theme.textSecondary)
                                Text("·")
                                    .foregroundStyle(Theme.textTertiary)
                            }
                            Image(systemName: Self.symbol(for: device))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.textSecondary)
                            Text(session == nil ? "Running on your \(device.name)" : "On your \(device.name)")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(session == nil
                ? "Today’s plan is running on your \(device.name). Show today."
                : "\(config?.name ?? "Session") on your \(device.name), \(session.map { Self.clock(of: $0, at: now) } ?? ""). Show today.")

            if state.canTakeOverDay(now: now) {
                ChipButton(label: "Take over", prominent: true, tint: config?.color ?? Theme.accent) {
                    state.takeOverDay()
                }
                .help("Run today from this \(DeviceKind.current.name) — the session, sit/stand and the plan move here")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .frame(height: SessionRow.height)
        .modifier(OptionalGlass(isOn: drawsGlass))
    }

    static func progress(of session: Session, at now: Date) -> Double {
        session.totalDuration > 0 ? min(1, now.timeIntervalSince(session.startDate) / session.totalDuration) : 1
    }

    static func clock(of session: Session, at now: Date) -> String {
        now > session.targetEndDate
            ? TimeFormatting.sessionClock(now.timeIntervalSince(session.targetEndDate), isOvertime: true)
            : TimeFormatting.sessionClock(session.targetEndDate.timeIntervalSince(now))
    }

    static func symbol(for device: DeviceKind) -> String {
        switch device {
        case .mac: "laptopcomputer"
        case .phone: "iphone"
        case .pad: "ipad"
        }
    }
}

/// How far the session has got, round its type's icon.
private struct ProgressRing: View {
    let progress: Double
    let color: Color
    let icon: String

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.25), lineWidth: 3)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            TypeIcon(symbol: icon, size: 13)
                .foregroundStyle(color)
        }
        .frame(width: 32, height: 32)
    }
}

private struct OptionalGlass: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn { content.glassPill() } else { content }
    }
}

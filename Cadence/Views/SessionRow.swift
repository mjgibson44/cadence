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
                            HStack(spacing: 6) {
                                Text(clock)
                                    .font(.system(size: 13, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(state.isInOvertime ? config.color : Theme.textSecondary)
                                // Which way you're meant to be at the desk,
                                // so it's there at a glance rather than
                                // worked out from the button beside it.
                                if config.sitStandEnabled, state.sitStandManager.isActive {
                                    let phase = state.sitStandManager.currentPhase
                                    Text("·")
                                        .foregroundStyle(Theme.textTertiary)
                                    Image(systemName: phase.icon)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(Theme.textSecondary)
                                    Text(phase.label)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                            }
                            .lineLimit(1)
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
}

/// What to start next, when nothing is running: the suggested type in its
/// colour, how long and why, and a Start that begins it — the session row's
/// shape, so the foot of the window always holds the next thing to do.
struct SuggestionRow: View {
    let state: AppState
    let suggestion: SessionSuggestion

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
        .glassPill()
    }
}

/// The session running on the Mac, on the phone: the session row's shape —
/// its type in a ring for how far it has got, its name, its clock — with
/// none of the controls, since it's the Mac's to change. Tapping it shows
/// the day it's part of.
struct RemoteSessionRow: View {
    let state: AppState
    let session: Session
    let now: Date

    var body: some View {
        if let config = state.sessionTypeStore.displayConfig(for: session.typeId) {
            let isOvertime = now > session.targetEndDate
            let clock = isOvertime
                ? TimeFormatting.sessionClock(now.timeIntervalSince(session.targetEndDate), isOvertime: true)
                : TimeFormatting.sessionClock(session.targetEndDate.timeIntervalSince(now))
            let progress = session.totalDuration > 0
                ? min(1, now.timeIntervalSince(session.startDate) / session.totalDuration) : 1
            Button {
                state.showDay(now)
            } label: {
                HStack(spacing: 10) {
                    ProgressRing(progress: progress, color: config.color, icon: config.icon)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(config.name)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            Text(clock)
                                .font(.system(size: 13, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(isOvertime ? config.color : Theme.textSecondary)
                            Text("·")
                                .foregroundStyle(Theme.textTertiary)
                            Image(systemName: "laptopcomputer")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.textSecondary)
                            Text("On your Mac")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .padding(.leading, 12)
                .padding(.trailing, 10)
                .frame(height: SessionRow.height)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .glassPill()
            .accessibilityLabel("\(config.name) on your Mac, \(clock). Show today.")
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

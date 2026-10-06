import SwiftUI

/// The running session as one row, like the Music app's mini player: its
/// type in a ring for how far it has got, its name and its clock — tap them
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
                            Text(clock)
                                .font(.system(size: 13, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(state.isInOvertime ? config.color : Theme.textSecondary)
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
                RowButton(label: "Later", help: "Not now") { state.dismissPosturePrompt() }
            }
            RowButton(label: "-5", help: "Five minutes less") { state.subtractFiveMinutes() }
                .disabled(state.isInOvertime)
                .opacity(state.isInOvertime ? 0.4 : 1)
            RowButton(label: "+5", help: "Five minutes more") { state.addFiveMinutes() }
            if config.sitStandEnabled, state.sitStandManager.isActive {
                let next = state.sitStandManager.currentPhase.next
                RowButton(symbol: next.icon,
                          help: next == .stand ? "Stand up" : "Sit down",
                          tint: state.posturePrompt != nil ? config.color : nil) {
                    state.acceptPostureSwitch()
                }
            }
            RowButton(symbol: "xmark", help: "End session") { state.endSession() }
        }
        .padding(.leading, 12)
        .padding(.trailing, 10)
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

/// One of the row's controls: a short word or an icon on a quiet round chip,
/// filled in `tint` when it's the thing being asked for.
private struct RowButton: View {
    var label: String? = nil
    var symbol: String? = nil
    let help: String
    var tint: Color? = nil
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Group {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 14, weight: .semibold))
                } else if let label {
                    Text(label)
                        .font(.system(size: 14, weight: .semibold))
                        .monospacedDigit()
                }
            }
            .foregroundStyle(tint == nil ? Theme.textPrimary : Theme.onFill)
            .padding(.horizontal, label == nil ? 0 : 10)
            .frame(minWidth: 34, minHeight: 34)
            .background(Capsule().fill(tint ?? Theme.textPrimary.opacity(isHovered ? 0.18 : 0.1)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct OptionalGlass: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn { content.glassPill() } else { content }
    }
}

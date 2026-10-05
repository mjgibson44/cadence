import SwiftUI

/// The session riding above the bar, like the Music app's mini player: its
/// type in a ring for how far it has got, its name and its clock. Tapping it
/// opens the session's own page, where its controls are. While the desk wants
/// changing, it asks that instead.
struct SessionRow: View {
    let state: AppState

    var body: some View {
        Group {
            if let prompt = state.posturePrompt {
                postureRow(prompt)
            } else if let session = state.activeSession,
                      let config = state.sessionTypeStore.displayConfig(for: session.typeId) {
                sessionRow(session: session, config: config)
            }
        }
        .frame(height: 52)
        .glassPill()
    }

    private func sessionRow(session: Session, config: SessionTypeConfig) -> some View {
        // Reading `remaining` ties the row to the timer's tick.
        let _ = state.timerEngine.remaining
        return Button {
            state.activePanel = .activeSession
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .stroke(config.color.opacity(0.25), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: state.isInOvertime ? 1 : session.progress)
                        .stroke(config.color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    TypeIcon(symbol: config.icon, size: 13)
                        .foregroundStyle(config.color)
                }
                .frame(width: 30, height: 30)
                Text(config.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(sessionClockText(state: state, session: session))
                    .font(.system(size: 16, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(state.isInOvertime ? config.color : Theme.textSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(config.name), \(sessionClockText(state: state, session: session)). Open the session.")
    }

    private func postureRow(_ prompt: PosturePhase) -> some View {
        HStack(spacing: 12) {
            TypeIcon(symbol: prompt.icon, size: 16)
                .foregroundStyle(state.activeColor)
                .frame(width: 30, height: 30)
            Text("Time to \(prompt == .stand ? "stand up" : "sit down")")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            Button(prompt == .stand ? "Stand" : "Sit") { state.acceptPostureSwitch() }
                .buttonStyle(.plain)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(state.activeColor)
            Button {
                state.dismissPosturePrompt()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Not now")
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    /// Liquid Glass where there is some; a material that reads the same way
    /// before it.
    func glassPill(in shape: some Shape = Capsule()) -> some View {
        modifier(GlassPill(shape: shape))
    }
}

private struct GlassPill<S: Shape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        if #available(iOS 26, macOS 26, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Theme.divider))
        }
    }
}

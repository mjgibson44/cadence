import SwiftUI

/// The running session, fixed under every page: its type and clock on one
/// row, its controls on the next. Also hosts the inline posture prompt and
/// the idle reminder. When nothing is running, the Day page keeps an idle bar
/// ("No Session Active" plus the recommended next session); the other pages
/// draw nothing at all.
struct ActiveSessionBar: View {
    @Bindable var state: AppState
    /// Whether the idle bar shows when no session is running.
    var showsIdleRow: Bool = false

    private var hasContent: Bool {
        state.posturePrompt != nil || state.activeSession != nil
            || state.isIdleNudgeVisible || showsIdleRow
    }

    var body: some View {
        if hasContent {
            VStack(spacing: 0) {
                Rectangle().fill(Theme.divider).frame(height: 1)
                VStack(alignment: .leading, spacing: 12) {
                    if let prompt = state.posturePrompt {
                        postureBanner(prompt)
                    }

                    if let session = state.activeSession,
                       let config = state.sessionTypeStore.config(for: session.typeId) {
                        activeContent(session: session, config: config)
                    } else {
                        // The reminder stands in for the idle row rather than
                        // stacking above it — there's nothing else to say
                        // when no session is running.
                        if state.isIdleNudgeVisible {
                            idleNudgeBanner
                        } else {
                            idleRow
                        }
                        recommendRow
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .background(Theme.background)
        }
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

    /// The running session's rows. A wide window fits everything on one line
    /// — name left, the progress bar filling the gap, then the clock and the
    /// controls on the far right. As the window narrows, the bar leaves the
    /// row and spans the full width above the name; then the controls drop to
    /// their own line, then the clock drops under the name.
    private func activeContent(session: Session, config: SessionTypeConfig) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                nameBlock(config: config)
                Spacer(minLength: 16)
                progressBar(session: session, config: config)
                    .frame(minWidth: 120, maxWidth: 260)
                detailText(session: session)
                HStack(spacing: 8) { controlButtons(config: config) }
                    .padding(.leading, 20)
            }
            VStack(alignment: .leading, spacing: 12) {
                progressBar(session: session, config: config)
                HStack(spacing: 12) {
                    nameBlock(config: config)
                    Spacer(minLength: 8)
                    detailText(session: session)
                }
                FlowLayout(spacing: 8) { controlButtons(config: config) }
            }
            VStack(alignment: .leading, spacing: 12) {
                progressBar(session: session, config: config)
                nameBlock(config: config)
                detailText(session: session)
                FlowLayout(spacing: 8) { controlButtons(config: config) }
            }
        }
    }

    /// How far the session has got, in the type's own color. Once the target
    /// has passed the track is full and turns amber, matching the "+Nm over"
    /// the clock switches to.
    private func progressBar(session: Session, config: SessionTypeConfig) -> some View {
        // Reading `remaining` ties the fill to the timer's tick.
        let _ = state.timerEngine.remaining
        let fraction = state.isInOvertime ? 1 : session.progress
        return SessionProgressBar(
            fraction: fraction,
            color: state.isInOvertime ? Theme.statusWarn : config.color
        )
    }

    private func nameBlock(config: SessionTypeConfig) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: Theme.radius)
                .fill(config.color)
                .frame(width: 34, height: 34)
                .overlay {
                    TypeIcon(symbol: config.icon, size: 17)
                        .foregroundStyle(Theme.onFill)
                }
            Text(config.name)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .scalableTitle()
        }
    }

    /// "until 8:45 • 20 / 45m", or the overtime accrued once the target has
    /// passed.
    private func detailText(session: Session) -> some View {
        // Reading `remaining` ties this row to the timer's tick.
        let _ = state.timerEngine.remaining
        var parts: [String] = []
        if state.isInOvertime {
            parts.append("+\(max(1, Int(session.overtime / 60)))m over")
        } else {
            parts.append("until \(session.targetEndDate.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute()))")
        }
        parts.append("\(Int(session.elapsed / 60)) / \(Int(session.totalDuration / 60))m")
        return Text(parts.joined(separator: "  •  "))
            .font(.system(size: 17))
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
    }

    /// The shared chips, then the one only the bar has: expanding the session
    /// onto its own page.
    @ViewBuilder private func controlButtons(config: SessionTypeConfig) -> some View {
        sessionControlChips(state: state, config: config)
        ChipIconButton(symbol: "arrow.up.left.and.arrow.down.right", label: "Expand") {
            state.activePanel = .activeSession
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

/// How far a running session has got: the track is the whole planned length,
/// the fill is what's gone. Shared by the session bar and its expanded page.
struct SessionProgressBar: View {
    let fraction: Double
    let color: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(Theme.chip)
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(color)
                    .frame(width: geo.size.width * min(1, max(0, fraction)))
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel("Session progress")
        .accessibilityValue("\(Int(min(1, max(0, fraction)) * 100)) percent")
    }
}

/// The chips that act on the running session, in the order both the bar and
/// the expanded page put them. While the sit/stand clock is running, the third
/// chip drives the desk rather than the session: standing up is the thing you
/// want one click away mid-session, and its label names the move to make.
/// Types without the clock keep the session switch there.
///
/// A free function rather than a view, so each chip stays its own subview and
/// a FlowLayout can wrap them.
@ViewBuilder
func sessionControlChips(state: AppState, config: SessionTypeConfig) -> some View {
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

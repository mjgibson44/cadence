import SwiftUI

/// The foot of the Mac's window, after the phone's: anything that needs an
/// answer — the plan's prompt, coming back from time away, a paused
/// autopilot, a moved plan, the idle reminder — as a card, the running
/// session as the phone's row, and + on its own — the session beside it when
/// the window is wide enough. Nothing running and nothing to answer, it's only the
/// buttons and what to start next.
///
/// The session's own controls are a click away, on its page.
struct ActiveSessionBar: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 10) {
            #if os(macOS)
            if let away = state.awayReturn {
                awayBanner(away)
            }

            if let offer = state.pilotOffer {
                pilotBanner(offer)
            } else if state.isPilotPaused(), let until = state.pilotPausedUntil {
                banner(icon: "pause.circle",
                       message: "Autopilot paused until \(TimeFormatting.compactClock(of: until))") {
                    ChipButton(label: "Resume") { state.resumePilot() }
                }
            }

            if let change = state.planChange {
                banner(icon: "arrow.triangle.swap", message: change.message) {
                    ChipButton(label: "Undo") { state.undoPlanChange() }
                    ChipButton(label: "OK") { state.dismissPlanChange() }
                }
            }
            #endif

            if state.isIdleNudgeVisible, state.activeSession == nil {
                idleNudgeBanner
            }

            #if os(macOS)
            // The session — or with none running, what to start next — and +
            // share a row where there's room for both, and a narrow window
            // stacks the row above.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    current
                        .frame(minWidth: 380, maxWidth: 520)
                    Spacer(minLength: 0)
                    AddMenuButton(state: state)
                }
                VStack(spacing: 10) {
                    current
                    HStack {
                        Spacer(minLength: 0)
                        AddMenuButton(state: state)
                    }
                }
            }
            #else
            if state.activeSession != nil {
                SessionRow(state: state)
            }
            #endif
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 14)
    }

    #if os(macOS)
    /// The running session; or, with nothing running and nothing being asked,
    /// what to start next — so the foot of the window is never without it.
    /// A meeting ended early is the case this is for: the plan gives its time
    /// back, and this says what to do with it. Once the day has been ended
    /// there's nothing left to suggest, so the foot is only +.
    @ViewBuilder private var current: some View {
        if state.activeSession != nil {
            SessionRow(state: state)
        } else if state.pilotOffer == nil, state.awayReturn == nil, !state.isDayEnded,
                  let suggestion = state.suggestedNextSession() {
            SuggestionRow(state: state, suggestion: suggestion)
        }
    }

    /// The plan's prompt: what it's nearly time for, and the ways to answer.
    /// Ticks every second so the count is live; at zero it waits.
    private func pilotBanner(_ offer: AppState.PilotOffer) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let text = state.promptText(for: offer, at: context.date)
            banner(icon: "sparkles", tint: state.promptColor(for: offer), message: text.title) {
                ChipButton(label: text.action, prominent: true, tint: state.promptColor(for: offer)) {
                    state.acceptPilotOffer()
                }
                ChipButton(label: "+10m") { state.skipPilotOffer(snooze: true) }
                ChipButton(label: state.skipLabel(for: offer)) { state.skipPilotOffer(snooze: false) }
                PilotPauseMenu(state: state)
            }
        }
    }

    /// Back from a while away with nothing running: one tap files it.
    private func awayBanner(_ away: AppState.AwaySpan) -> some View {
        banner(icon: "figure.walk",
               message: "Away \(TimeFormatting.compactRange(from: away.from, to: away.to)). Was that…") {
            AwayChoices(state: state, away: away)
        }
    }
    #endif

    private var idleNudgeBanner: some View {
        banner(icon: "bell.badge", message: "You're working without a session") {
            ChipButton(label: "Start Session", prominent: true) {
                state.dismissIdleNudge(startingSession: true)
                state.activePanel = .newSession
            }
            ChipButton(label: "Dismiss") { state.dismissIdleNudge() }
        }
    }

    /// Inline banner. The message and its buttons share one row whenever the
    /// window is wide enough to fit them at full size; otherwise the message
    /// takes its own line so the text never gets squeezed into a
    /// one-character column, and the buttons wrap below it.
    private func banner<Buttons: View>(
        icon: String,
        tint: Color = Theme.accent,
        message: String,
        @ViewBuilder buttons: () -> Buttons
    ) -> some View {
        let messageRow = HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(tint)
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
        .padding(14)
        .glassPill(in: RoundedRectangle(cornerRadius: 22))
    }
}

/// How far a running session has got: the track is the whole planned length,
/// the fill is what's gone. Shared by the session bar and its expanded page.
struct SessionProgressBar: View {
    let fraction: Double
    let color: Color
    /// Tall enough to read as a bar of its own above the row, rather than as
    /// a rule under it.
    var height: CGFloat = 14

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

/// What's left on the session's clock: "24:31", or "1:04:12" once an hour is
/// in play. Past the target it counts the overtime up instead. Shared by the
/// bar and the expanded page so both read the same number.
func sessionClockText(state: AppState, session: Session) -> String {
    TimeFormatting.sessionClock(
        state.isInOvertime ? session.overtime : state.timerEngine.remaining,
        isOvertime: state.isInOvertime
    )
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
    #if os(macOS)
    if state.isOnNothingBreak {
        if state.offersBreakPlaylist {
            ChipButton(label: "Start playlist") { state.startBreakPlaylist() }
        }
        ChipButton(label: state.breakMusic.isPlaying ? "Pause music" : "Play music") {
            state.toggleMusic()
        }
    }
    #endif
    if config.sitStandEnabled, state.sitStandManager.isActive {
        ChipButton(label: state.sitStandManager.currentPhase.next == .stand ? "Stand up" : "Sit down") {
            state.acceptPostureSwitch()
        }
    } else {
        ChipButton(label: "Switch") { state.beginSwitch() }
    }
    ChipButton(label: "End") { state.endSession() }
}

extension AppState {
    /// The running session's colour, or the accent with nothing running.
    var activeColor: Color {
        activeSession.flatMap { sessionTypeStore.displayConfig(for: $0.typeId)?.color } ?? Theme.accent
    }

    /// A prompt's colour: the session it suggests — a break's purple for
    /// "Break in 0:24" — or, for one about ending, the session running.
    func promptColor(for offer: PilotOffer) -> Color {
        offer.block.typeId.flatMap { sessionTypeStore.displayConfig(for: $0)?.color } ?? activeColor
    }
}

import SwiftUI

/// The running session, fixed under every page: its type and clock on one
/// row, its controls on the next. Also hosts the inline posture prompt and
/// the idle reminder. With nothing running it keeps an idle row instead —
/// "No Session Active", what to run next, and the way in — so every page
/// ends in the same bar whether or not a session is on.
struct ActiveSessionBar: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.divider).frame(height: 1)
            VStack(alignment: .leading, spacing: 12) {
                // The plan's own voice — the Mac's alone, since the phone
                // doesn't plan the day.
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
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .background(Theme.background)
    }

    /// Nothing running: what the bar says so, what it suggests doing about
    /// it, and the way in — all on one line, the suggestion sitting with the
    /// button rather than on a row of its own. A narrow window says the same
    /// things in fewer words, and a little smaller, before anything wraps.
    ///
    /// There is no middle rung carrying a shortened version of the word: on a
    /// phone the row is always narrow, so "Recommended" was effectively the
    /// permanent label there, and a chip in the type's own colour beside the
    /// New button already reads as the thing being suggested.
    private var idleRow: some View {
        ViewThatFits(in: .horizontal) {
            idleContent(IdleStyle(title: "No Session Active", recommend: "Recommend next",
                                  start: "New Session"))
            idleContent(IdleStyle(title: "No Session", recommend: nil, start: "New",
                                  titleSize: 16, labelSize: 14, compact: true, spacing: 6,
                                  labelGap: 10))
        }
    }

    /// One rung of the idle row's ladder: the words it uses at that width and
    /// how big it says them.
    private struct IdleStyle {
        let title: String
        let recommend: String?
        let start: String
        var titleSize: CGFloat = 18
        var labelSize: CGFloat = 17
        /// Tightens the suggestion button, which carries an icon and so costs
        /// the most width of anything on the row.
        var compact = false
        var spacing: CGFloat = 12
        /// Between the word and the button it introduces — wider than the
        /// row's own gaps, so the two read as a phrase and its answer rather
        /// than as one crowded pair.
        var labelGap: CGFloat = 16
    }

    private func idleContent(_ style: IdleStyle) -> some View {
        HStack(spacing: style.spacing) {
            Text(style.title)
                .font(.system(size: style.titleSize, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .fixedSize()
                .scalableTitle()
            // A floor only — at any width that fits, this gap is what grows.
            Spacer(minLength: 4)
            recommendation(style)
            ChipButton(label: style.start) {
                state.activePanel = .newSession
            }
        }
    }

    /// What to do next, and one press to do it: the type in its own colour,
    /// wearing its icon, so the thing being suggested is also the button that
    /// starts it. The word in front of it drops away when the row is too
    /// narrow to say it — and the whole thing does when recommendations are
    /// switched off, rather than leaving a label introducing nothing.
    @ViewBuilder
    private func recommendation(_ style: IdleStyle) -> some View {
        if state.showsSuggestions, let suggestion = state.suggestedNextSession() {
            HStack(spacing: style.labelGap) {
                if let label = style.recommend {
                    Text(label)
                        .font(.system(size: style.labelSize))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                suggestionButton(suggestion, compact: style.compact)
            }
        }
    }

    /// The suggested type as a chip in its own colour — the same shape the
    /// bar's other chips take, filled rather than grey, since this one names
    /// what it starts.
    private func suggestionButton(_ suggestion: SessionSuggestion, compact: Bool) -> some View {
        Button {
            state.startSuggestedSession()
        } label: {
            HStack(spacing: compact ? 5 : 7) {
                TypeIcon(symbol: suggestion.config.icon, size: compact ? 13 : 14)
                Text(suggestion.config.name)
                    .font(.system(size: compact ? 13 : 14, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(Theme.onFill)
            .padding(.horizontal, compact ? 9 : 12)
            .padding(.vertical, 8)
            .background(suggestion.config.color)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
        .help(suggestion.reason ?? "")
    }

    /// The running session's rows. The progress bar always spans the full
    /// width on top; under it, a wide window fits everything on one line —
    /// type and countdown left, then where the session lands and the controls
    /// on the far right. As the window narrows the controls drop to their own
    /// line, then the end time drops under the name.
    private func activeContent(session: Session, config: SessionTypeConfig) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            progressBar(session: session, config: config)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    nameBlock(session: session, config: config)
                    Spacer(minLength: 16)
                    detailText(session: session)
                    HStack(spacing: 8) { controlButtons(config: config) }
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        nameBlock(session: session, config: config)
                        Spacer(minLength: 8)
                        detailText(session: session)
                    }
                    FlowLayout(spacing: 8) { controlButtons(config: config) }
                }
                VStack(alignment: .leading, spacing: 12) {
                    nameBlock(session: session, config: config)
                    detailText(session: session)
                    FlowLayout(spacing: 8) { controlButtons(config: config) }
                }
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
            color: config.color
        )
    }

    /// The type, and beside it what's left on its clock — the number you look
    /// down at the bar to read, so it sits next to the name rather than off in
    /// the details.
    private func nameBlock(session: Session, config: SessionTypeConfig) -> some View {
        // Reading `remaining` ties the clock to the timer's tick.
        let _ = state.timerEngine.remaining
        return HStack(spacing: 12) {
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
            Text(sessionClockText(state: state, session: session))
                .font(.system(size: 20, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(state.isInOvertime ? config.color : Theme.textSecondary)
                .lineLimit(1)
        }
    }

    /// "until 8:45", or the overtime accrued once the target has passed.
    private func detailText(session: Session) -> some View {
        // Reading `remaining` ties this row to the timer's tick.
        let _ = state.timerEngine.remaining
        let text = state.isInOvertime
            ? "+\(max(1, Int(session.overtime / 60)))m over"
            : "until \(session.targetEndDate.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute()))"
        return Text(text)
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

    #if os(macOS)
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

    private func postureBanner(_ prompt: PosturePhase) -> some View {
        banner(icon: prompt.icon, tint: state.activeColor, message: "Time to \(prompt == .stand ? "stand up" : "sit down")") {
            ChipButton(label: prompt == .stand ? "Stand up" : "Sit down", prominent: true,
                       tint: state.activeColor) {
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
        ChipButton(label: state.preferences.breakPlaysMusic ? "Music off" : "Music on") {
            state.toggleBreakMusic()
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

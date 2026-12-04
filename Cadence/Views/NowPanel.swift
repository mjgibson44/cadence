import SwiftUI

/// The Mac's second column, beside the single page: what's happening now,
/// in the middle of it. The running session large, with its controls — or
/// with nothing running, what the plan has next and a way to start it.
/// While a session runs, the plan's recommendation (or a suggestion) waits
/// along the foot.
struct NowPanel: View {
    @Bindable var state: AppState

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                TimelineView(.periodic(from: .now, by: state.pilotOffer == nil ? 30 : 1)) { context in
                    let now = context.date
                    VStack(spacing: 0) {
                        Spacer(minLength: 24)
                        // The plan's prompt is answered in the card below —
                        // the session's, or the next block's — rather than in
                        // a banner over it.
                        VStack(spacing: 28) {
                            DayPromptBanners(state: state,
                                             showsPilotOffer: state.activeSession == nil
                                                && state.upcomingPlan(now: now).isEmpty)
                            nowSection(now)
                        }
                        Spacer(minLength: 24)
                        upNext(now)
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 24)
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                    // The card sits in the middle of the column; what's next
                    // waits along its foot.
                    .frame(minHeight: geo.size.height)
                }
            }
            .scrollIndicators(.hidden)
        }
        .background(Theme.surface)
    }

    // MARK: - Now

    @ViewBuilder
    private func nowSection(_ now: Date) -> some View {
        if let session = state.activeSession,
           let config = state.sessionTypeStore.config(for: session.typeId) {
            NowSessionCard(state: state, session: session, config: config)
        } else if state.showsElsewhereRow(now: now) {
            ElsewhereRow(state: state)
        } else {
            VStack(spacing: 20) {
                NextUpCard(state: state, now: now)
                QuickStartList(state: state)
            }
        }
    }

    // MARK: - At the foot

    /// While a session runs: what the plan recommends next ("Workout is
    /// due") with the ways to answer it, or else a suggestion — along the
    /// foot on a faint panel. With nothing running the card in the middle
    /// already carries them, so the foot stays empty.
    @ViewBuilder
    private func upNext(_ now: Date) -> some View {
        if state.activeSession != nil {
            if let offer = state.pilotOffer {
                let text = state.promptText(for: offer, at: now)
                footPanel {
                    VStack(spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles")
                                .foregroundStyle(state.promptColor(for: offer))
                            Text(text.title)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary)
                        }
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) { pilotOfferChips(state: state, offer: offer, action: text.action) }
                            FlowLayout(spacing: 8) { pilotOfferChips(state: state, offer: offer, action: text.action) }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            } else if let suggestion = state.suggestedNextSession(at: now) {
                footPanel {
                    NowSuggestionRow(state: state, suggestion: suggestion)
                }
            }
        }
    }

    private func footPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
        .padding(.vertical, 14)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.chip.opacity(0.45)))
    }
}

/// A row that lights up under the pointer.
private struct NowRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        NowRowBody(configuration: configuration)
    }

    private struct NowRowBody: View {
        let configuration: Configuration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .background(RoundedRectangle(cornerRadius: 10)
                    .fill(configuration.isPressed ? Theme.chipPressed : isHovered ? Theme.chip : .clear))
                .onHover { isHovered = $0 }
        }
    }
}

/// The running session, large — the panel's main thing: its type, the
/// clock, how far it's got, and the same controls the bar and the session
/// page carry.
private struct NowSessionCard: View {
    @Bindable var state: AppState
    let session: Session
    let config: SessionTypeConfig

    var body: some View {
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: Theme.radius)
                .fill(config.color)
                .frame(width: 64, height: 64)
                .overlay {
                    TypeIcon(symbol: config.icon, size: 32)
                        .foregroundStyle(Theme.onFill)
                }
            Text(config.name)
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .padding(.top, 14)
            // Only the clock and its bar follow the timer's tick; the chips
            // and the rest of the panel stay put between ticks.
            NowSessionClock(state: state, session: session, config: config)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { sessionControlChips(state: state, config: config) }
                FlowLayout(spacing: 10) { sessionControlChips(state: state, config: config) }
            }
            .padding(.top, 24)
        }
        // Straight on the panel, its whole width: no card behind it.
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
    }
}

/// The running session's clock, what it runs until, and its progress: the
/// only part of the Now panel that redraws on every tick of the timer.
private struct NowSessionClock: View {
    let state: AppState
    let session: Session
    let config: SessionTypeConfig

    var body: some View {
        // Reading `remaining` ties this view, and only this one, to the tick.
        let _ = state.timerEngine.remaining
        VStack(spacing: 0) {
            Text(sessionClockText(state: state, session: session))
                .font(.system(size: 96, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(state.isInOvertime ? config.color : Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .padding(.top, 10)
            Text(state.isInOvertime
                 ? "over by \(max(1, Int(session.overtime / 60)))m"
                 : "until " + TimeFormatting.compactClock(of: session.targetEndDate))
                .font(.system(size: 17))
                .foregroundStyle(Theme.textSecondary)
            SessionProgressBar(fraction: state.isInOvertime ? 1 : session.progress,
                               color: config.color, height: 16)
                .padding(.top, 24)
        }
        // A fixed height, so a tick's new digits are measured here and stop
        // here, rather than sending the whole window back through layout.
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
    }

    static let height: CGFloat = 10 + 116 + 22 + 24 + 16
}

/// The plan's recommendation when there's nothing planned next: a type and
/// a length, one click to start it.
private struct NowSuggestionRow: View {
    let state: AppState
    let suggestion: SessionSuggestion

    var body: some View {
        Button {
            state.startSuggestedSession()
        } label: {
            HStack(spacing: 12) {
                TypeIcon(symbol: suggestion.config.icon, size: 15)
                    .foregroundStyle(suggestion.config.color)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(suggestion.config.name) · \(TimeFormatting.durationLabel(minutes: suggestion.minutes))")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(suggestion.reason ?? "Suggested")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text("Start")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.onFill)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(Capsule().fill(suggestion.config.color))
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(NowRowStyle())
    }
}

/// Nothing running: the everyday session types at their usual lengths,
/// each started in one click, and New Session for anything else — the same
/// rows the + menu leads with.
private struct QuickStartList: View {
    let state: AppState

    var body: some View {
        let quick = AddMenuItem.quickSessions(state)
        if state.preferences.sessionsEnabled {
            VStack(alignment: .leading, spacing: 6) {
                Text("Start a session")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 8)
                VStack(spacing: 0) {
                    ForEach(quick) { item in
                        AddMenuRow(item: item, metrics: .phone, action: item.action)
                    }
                    let more = AddMenuItem(title: "New Session", icon: "plus", color: Theme.textSecondary) {
                        state.beginSessionFromMenu()
                    }
                    AddMenuRow(item: more, metrics: .phone, action: more.action)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Nothing running: what the plan has under way or next, with a button to
/// start it — or, with no plan yet, a way to make one. The next meeting on
/// the calendar under it.
private struct NextUpCard: View {
    @Bindable var state: AppState
    let now: Date

    var body: some View {
        let block = state.upcomingPlan(now: now).first
        VStack(alignment: .leading, spacing: 14) {
            if let block {
                let config = block.typeId.flatMap { state.sessionTypeStore.config(for: $0) }
                let isUnderWay = block.start <= now
                let offerText = state.pilotOffer.map { state.promptText(for: $0, at: now) }
                Text(offerText?.title ?? (isUnderWay ? "Planned now" : "Up next · in \(TimeFormatting.durationLabel(minutes: max(1, Int(block.start.timeIntervalSince(now) / 60))))"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: Theme.radius)
                        .fill(config?.color ?? Theme.chip)
                        .frame(width: 44, height: 44)
                        .overlay {
                            TypeIcon(symbol: config?.icon ?? "calendar", size: 22)
                                .foregroundStyle(config == nil ? Theme.textSecondary : Theme.onFill)
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(block.title)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        Text("\(TimeFormatting.compactClock(of: block.start)) – \(TimeFormatting.compactClock(of: block.end))")
                            .font(.system(size: 15))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                if let offer = state.pilotOffer, let offerText {
                    // The plan is asking: its own answers, here rather than
                    // in a banner over the panel.
                    FlowLayout(spacing: 8) {
                        pilotOfferChips(state: state, offer: offer, action: offerText.action)
                    }
                } else if let config {
                    let minutes = max(5, Int(block.end.timeIntervalSince(max(now, block.start)) / 60))
                    Button {
                        state.selectedTypeId = config.id
                        state.selectPreset(minutes)
                        state.startSession()
                    } label: {
                        Text(isUnderWay ? "Start \(config.name) · \(TimeFormatting.durationLabel(minutes: minutes))"
                                        : "Start \(config.name) now")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.onFill)
                            .padding(.horizontal, 18)
                            .frame(height: 40)
                            .background(Capsule().fill(config.color))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            } else if let suggestion = state.suggestedNextSession(at: now) {
                Text("Suggested next")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: Theme.radius)
                        .fill(suggestion.config.color)
                        .frame(width: 44, height: 44)
                        .overlay {
                            TypeIcon(symbol: suggestion.config.icon, size: 22)
                                .foregroundStyle(Theme.onFill)
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(suggestion.config.name)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        Text(suggestion.reason ?? TimeFormatting.durationLabel(minutes: suggestion.minutes))
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(2)
                    }
                }
                Button {
                    state.startSuggestedSession()
                } label: {
                    Text("Start \(suggestion.config.name) · \(TimeFormatting.durationLabel(minutes: suggestion.minutes))")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.onFill)
                        .padding(.horizontal, 18)
                        .frame(height: 40)
                        .background(Capsule().fill(suggestion.config.color))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Text("Nothing running")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Text(state.todayPlan == nil
                     ? "Plan the day and what's next shows here."
                     : "Nothing else planned today.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textSecondary)
                if state.todayPlan == nil {
                    Button {
                        state.activePanel = .morning
                    } label: {
                        Text("Plan the day")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.onFill)
                            .padding(.horizontal, 18)
                            .frame(height: 40)
                            .background(Capsule().fill(Theme.accent))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            if let event = state.calendarService.nextEvent, event.startDate > now,
               Calendar.current.isDate(event.startDate, inSameDayAs: now) {
                HStack(spacing: 8) {
                    Image(systemName: "calendar")
                        .foregroundStyle(Theme.textTertiary)
                    Text("\(event.title ?? "Event") at \(TimeFormatting.compactClock(of: event.startDate))")
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                .font(.system(size: 14))
                .padding(.top, 2)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.card))
    }
}


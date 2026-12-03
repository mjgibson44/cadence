import SwiftUI

/// The foot of the Mac's window: a bar across its whole width — the tabs on
/// the left, the running session in the middle, + on the far right — and
/// anything that needs an answer — the plan's prompt, a paused autopilot, a
/// moved plan, the idle reminder — as cards floating right above it. Nothing
/// running and nothing to answer, the session's place says what to start
/// next; nothing to say there either, the bar is just the tabs and +.
///
/// The session's own controls are a click away, on its page.
struct ActiveSessionBar: View {
    @Bindable var state: AppState
    /// The Mac's bar along the window's foot, or the phone's in a narrow
    /// window. The phone draws its own foot.
    var foot: Foot = .docked

    enum Foot {
        /// A bar along the window's whole foot.
        case docked
        /// The phone's: the session above, the tabs filling the row with +
        /// beside them — for a window too narrow for the bar.
        case phone
    }

    /// The cards' widest: about the pages' own column. The phone's cards keep
    /// to the session row's narrower measure.
    #if os(macOS)
    static let contentWidth: CGFloat = 700
    #else
    static let contentWidth: CGFloat = 540
    #endif

    /// The bar's fill, on the Mac and the phone alike.
    static let barColor = Color(white: 0.11)

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                prompts
                #if os(iOS)
                if state.activeSession != nil {
                    SessionRow(state: state)
                }
                #endif
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)
            #if os(macOS)
            switch foot {
            case .docked: dockedBar
            case .phone: phoneFoot
            }
            #endif
        }
    }

    @ViewBuilder private var prompts: some View {
        DayPromptBanners(state: state)
            .frame(maxWidth: Self.contentWidth)

        if state.isIdleNudgeVisible, state.activeSession == nil {
            promptBanner(icon: "bell.badge", message: "You're working without a session") {
                ChipButton(label: "Start Session", prominent: true) {
                    state.dismissIdleNudge()
                    state.activePanel = .newSession
                }
                ChipButton(label: "Dismiss") { state.dismissIdleNudge() }
            }
            .frame(maxWidth: Self.contentWidth)
        }
    }

    #if os(macOS)
    /// The phone's foot: a solid bar across the window's foot, as the wide
    /// window's is — the session in its own row, a rule, and under it the
    /// tabs at the left and + at the right.
    private var phoneFoot: some View {
        VStack(spacing: 0) {
            if hasCurrent {
                current(glass: false)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
                Rectangle().fill(Theme.divider).frame(height: 1)
            }
            HStack(spacing: 10) {
                AppTabBar(state: state, phoneSized: true, drawsGlass: false)
                Spacer(minLength: 0)
                AddMenuButton(state: state, drawsGlass: false)
                    .scaleEffect(AppTabBar.rowHeight / AddMenuButton.size)
                    .frame(width: AppTabBar.rowHeight, height: AppTabBar.rowHeight)
            }
            // On the session row's insets, so the Home pill starts where the
            // session's ring does and + ends where its X does.
            .padding(.leading, SessionRow.leadingInset)
            .padding(.trailing, SessionRow.trailingInset)
            .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity)
        .background(Self.barColor)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.divider).frame(height: 1)
        }
    }

    /// The full-width foot: the tabs at the left, + at the far right, and
    /// the session — or what to start next — in the middle, straight on the
    /// bar, which runs edge to edge with a rule along its top. Too narrow for
    /// one row, `RootView` asks for the phone's foot instead.
    private var dockedBar: some View {
        HStack(spacing: 16) {
            AppTabBar(state: state, drawsGlass: false)
                .frame(maxWidth: .infinity, alignment: .leading)
            if hasCurrent {
                current(glass: false)
                    .frame(minWidth: 400, maxWidth: 600)
            }
            AddMenuButton(state: state, drawsGlass: false)
                .scaleEffect(0.84)
                .frame(width: AddMenuButton.size * 0.84, height: AddMenuButton.size * 0.84)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Self.barColor)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.divider).frame(height: 1)
        }
    }

    /// Whether the session's place has anything in it.
    private var hasCurrent: Bool {
        state.activeSession != nil || state.showsElsewhereRow()
            || (state.pilotOffer == nil && !state.isDayEnded && state.suggestedNextSession() != nil)
    }

    /// The running session; or the one running on another device, with the
    /// way to take it over; or, with nothing running and nothing being asked,
    /// what to start next — so the foot of the window is never without it.
    /// A meeting ended early is the case this is for: the plan gives its time
    /// back, and this says what to do with it. Once the day has been ended
    /// there's nothing left to suggest, so the foot is only the tabs and +.
    @ViewBuilder private func current(glass: Bool) -> some View {
        if state.activeSession != nil {
            SessionRow(state: state, drawsGlass: glass)
        } else if state.showsElsewhereRow() {
            ElsewhereRow(state: state, drawsGlass: glass)
        } else if state.pilotOffer == nil, !state.isDayEnded,
                  let suggestion = state.suggestedNextSession() {
            SuggestionRow(state: state, suggestion: suggestion, drawsGlass: glass)
        }
    }
    #endif
}

/// Anything about the day that needs an answer, as cards: the plan's prompt,
/// a paused autopilot, a moved plan. Shared by the Mac's foot and the phone's.
struct DayPromptBanners: View {
    @Bindable var state: AppState
    /// Off where the plan's prompt is answered in a card of its own — the
    /// Mac's Now panel, whose Up next card carries the same buttons.
    var showsPilotOffer = true

    var body: some View {
        if let offer = state.pilotOffer, showsPilotOffer {
            pilotBanner(offer)
        } else if state.isPilotPaused(), state.holdsDay(), let until = state.pilotPausedUntil {
            promptBanner(icon: "pause.circle",
                         message: "Autopilot paused until \(TimeFormatting.compactClock(of: until))") {
                ChipButton(label: "Resume") { state.resumePilot() }
            }
        }

        if let change = state.planChange {
            promptBanner(icon: "arrow.triangle.swap", message: change.message) {
                ChipButton(label: "Undo") { state.undoPlanChange() }
                ChipButton(label: "OK") { state.dismissPlanChange() }
            }
        }
    }

    /// The plan's prompt: what it's nearly time for, and the ways to answer.
    /// Ticks every second so the count is live; at zero it waits.
    private func pilotBanner(_ offer: AppState.PilotOffer) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let text = state.promptText(for: offer, at: context.date)
            promptBanner(icon: "sparkles", tint: state.promptColor(for: offer), message: text.title) {
                pilotOfferChips(state: state, offer: offer, action: text.action)
            }
        }
    }
}

/// The ways to answer the plan's prompt, shared by its banner and the Mac's
/// Now panel.
@ViewBuilder
func pilotOfferChips(state: AppState, offer: AppState.PilotOffer, action: String) -> some View {
    ChipButton(label: action, prominent: true, tint: state.promptColor(for: offer)) {
        state.acceptPilotOffer()
    }
    // An anchor — a workout, lunch — can be put off ten minutes, put off for
    // longer, or dropped for today.
    if state.offersNotToday(for: offer) {
        ChipButton(label: "+10m") { state.skipPilotOffer(snooze: true) }
        ChipButton(label: "Skip") { state.skipPilotOffer(snooze: false) }
        ChipButton(label: "Not today") { state.dropPilotOffer() }
    } else {
        ChipButton(label: "+10m") { state.skipPilotOffer(snooze: true) }
        ChipButton(label: state.skipLabel(for: offer)) { state.skipPilotOffer(snooze: false) }
    }
    PilotPauseMenu(state: state)
}

/// An inline card. The message and its buttons share one row whenever there's
/// room to fit them at full size; otherwise the message takes its own line so
/// the text never gets squeezed into a one-character column, and the buttons
/// wrap below it.
func promptBanner<Buttons: View>(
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
        breakSoundChips(state: state)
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

/// The app's tab bar, at the foot of the window or the phone: Home and the
/// Day, as one glass capsule of icons over their names, as Apple's own tab
/// bar draws them — the names white,
/// the one showing in the accent colour on a darker pill. On the Mac a page
/// Home's cards opened keeps Home lit, since it's Home's; on the phone
/// tapping the tab already showing takes it back to its first page.
struct AppTabBar: View {
    let state: AppState
    /// The phone's: bigger tabs, the capsule hugging them at the row's left.
    var phoneSized = false
    /// A phone-sized tab's room either side of its word, and its narrowest.
    static let phoneTabPadding: CGFloat = 20
    static let phoneTabMinWidth: CGFloat = 76
    /// False where it already sits on a surface of its own — the Mac's bar.
    var drawsGlass = true

    /// The phone's row: the capsule's height, and the + circle's beside it.
    static let rowHeight: CGFloat = 62

    var body: some View {
        HStack(spacing: phoneSized ? 0 : 2) {
            ForEach(AppMode.tabs(state.preferences)) { page in
                AppTabButton(page: page, isSelected: page == selected, phoneSized: phoneSized) {
                    #if os(iOS)
                    state.selectTab(page)
                    #else
                    state.showTab(page)
                    #endif
                }
            }
        }
        .padding(.vertical, phoneSized ? 5 : 4)
        // On a bar of its own the first tab starts at the bar's edge; in
        // glass it keeps clear of the capsule's.
        .padding(.horizontal, drawsGlass ? (phoneSized ? 5 : 4) : 0)
        .modifier(OptionalGlassPill(isOn: drawsGlass))
    }

    private var selected: AppMode {
        #if os(iOS)
        AppMode.tabs(state.preferences).contains(state.tab) ? state.tab : .home
        #else
        state.mode.isTab ? state.mode : .home
        #endif
    }
}

private struct AppTabButton: View {
    let page: AppMode
    let isSelected: Bool
    let phoneSized: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: phoneSized ? 2 : 3) {
                Image(systemName: page.tabIcon)
                    .symbolVariant(isSelected ? .fill : .none)
                    .font(.system(size: phoneSized ? 21 : 17, weight: .medium))
                    .frame(height: phoneSized ? 26 : 20)
                Text(page.tabLabel)
                    .font(.system(size: phoneSized ? 11 : 10, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(isSelected ? Theme.accent : labelColor)
            // The phone's tabs as wide as their words, with room either side.
            .padding(.horizontal, phoneSized ? AppTabBar.phoneTabPadding : 0)
            .frame(minWidth: phoneSized ? AppTabBar.phoneTabMinWidth : 58)
            .frame(width: phoneSized ? nil : 58,
                   height: phoneSized ? AppTabBar.rowHeight - 10 : 44)
            .background(Capsule().fill(isSelected ? pill : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(page.tabLabel)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// White on the phone, as Apple's bar writes its tabs; the Mac's quieter
    /// grey lifts as the pointer comes over it.
    private var labelColor: Color {
        if phoneSized { return Theme.textPrimary }
        return isHovered ? Theme.textPrimary : Theme.textSecondary
    }

    /// The tab showing, set into the glass: darker on the phone, as Apple's
    /// bar has it.
    private var pill: Color {
        phoneSized ? Color.black.opacity(0.3) : Theme.controlHover
    }
}

/// Glass, or nothing where the view already sits on a surface of its own.
struct OptionalGlassPill: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn { content.glassPill() } else { content }
    }
}

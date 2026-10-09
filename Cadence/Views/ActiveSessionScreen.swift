import SwiftUI

/// The running session on a page of its own: the same clock, bar and controls
/// the session bar carries, sized to be read from across the room. Opened by
/// the bar's expand chip, closed by the collapse chip in its top corner —
/// and by the session itself ending.
struct ActiveSessionScreen: View {
    @Bindable var state: AppState

    var body: some View {
        #if os(iOS)
        // A break on the phone is its light; once it runs over, the break's
        // done and the page is the usual one, saying by how much.
        if state.isOnNothingBreak, !state.isInOvertime {
            BreakScreen(state: state)
        } else {
            sessionPage
        }
        #else
        sessionPage
        #endif
    }

    private var sessionPage: some View {
        VStack(spacing: 0) {
            header
            if let session = state.activeSession,
               let config = state.sessionTypeStore.config(for: session.typeId) {
                content(session: session, config: config)
            } else {
                // Defensive: ending a session closes this page, so there
                // should never be nothing to show.
                Spacer()
                Text("No Session Active")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            ChipIconButton(symbol: "arrow.down.right.and.arrow.up.left", label: "Collapse") {
                state.activePanel = nil
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    /// Centred in the page: the type, the clock counting down, how far it has
    /// got, and the same chips the bar carries.
    private func content(session: Session, config: SessionTypeConfig) -> some View {
        // Reading `remaining` ties the page to the timer's tick.
        let _ = state.timerEngine.remaining
        return VStack(spacing: 0) {
            Spacer(minLength: 0)

            RoundedRectangle(cornerRadius: Theme.radius)
                .fill(config.color)
                .frame(width: 76, height: 76)
                .overlay {
                    TypeIcon(symbol: config.icon, size: 38)
                        .foregroundStyle(Theme.onFill)
                }
            Text(config.name)
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .scalableTitle()
                .padding(.top, 18)

            Text(sessionClockText(state: state, session: session))
                .font(.system(size: 84, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(state.isInOvertime ? config.color : Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .padding(.top, 24)

            Text(detailLine(session: session))
                .font(.system(size: 18))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.top, 6)

            SessionProgressBar(
                fraction: state.isInOvertime ? 1 : session.progress,
                color: config.color,
                height: 18
            )
            .padding(.top, 28)
            .sheetContentWidth()
            .padding(.horizontal, 24)

            controls(config: config)
                .padding(.top, 32)
                .padding(.horizontal, 24)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }

    /// The chips, centred on one row while they fit and wrapped underneath
    /// each other when they don't.
    private func controls(config: SessionTypeConfig) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { sessionControlChips(state: state, config: config) }
            FlowLayout(spacing: 10) { sessionControlChips(state: state, config: config) }
        }
    }

    /// The line under the clock — where the session lands, the same fact the
    /// bar states beside its own clock.
    private func detailLine(session: Session) -> String {
        state.isInOvertime
            ? "over by \(max(1, Int(session.overtime / 60)))m"
            : "until \(session.targetEndDate.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute()))"
    }
}

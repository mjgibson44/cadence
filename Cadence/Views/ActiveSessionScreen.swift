import SwiftUI

/// The running session on a page of its own: the same clock, bar and controls
/// the session bar carries, sized to be read from across the room. Opened by
/// the bar's expand chip, closed by the collapse chip in its top corner —
/// and by the session itself ending.
struct ActiveSessionScreen: View {
    @Bindable var state: AppState

    var body: some View {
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

            Text(clockText(session: session))
                .font(.system(size: 84, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(state.isInOvertime ? Theme.statusWarn : Theme.textPrimary)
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
                color: state.isInOvertime ? Theme.statusWarn : config.color,
                height: 10
            )
            .padding(.top, 28)
            .sheetContentWidth()
            .padding(.horizontal, 24)

            if let posture = postureLine(config: config) {
                Text(posture)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .padding(.top, 12)
            }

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

    /// What's left, big: "24:31", or "1:04:12" once an hour is in play. Past
    /// the target it counts the overtime up instead, matching the bar.
    private func clockText(session: Session) -> String {
        let seconds = state.isInOvertime ? session.overtime : state.timerEngine.remaining
        let total = max(0, Int(ceil(seconds)))
        let body = total >= 3600
            ? String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
            : TimeFormatting.mmss(seconds)
        return state.isInOvertime ? "+" + body : body
    }

    /// The line under the clock — where the session lands and how much of it
    /// has gone, the same facts the bar states in its own row.
    private func detailLine(session: Session) -> String {
        var parts: [String] = []
        if state.isInOvertime {
            parts.append("over by \(max(1, Int(session.overtime / 60)))m")
        } else {
            parts.append("until \(session.targetEndDate.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute()))")
        }
        parts.append("\(Int(session.elapsed / 60)) / \(Int(session.totalDuration / 60))m")
        return parts.joined(separator: "  •  ")
    }

    /// The desk's clock, for types that run one: which posture is on and how
    /// long until it switches.
    private func postureLine(config: SessionTypeConfig) -> String? {
        guard config.sitStandEnabled, state.sitStandManager.isActive else { return nil }
        let manager = state.sitStandManager
        // Rounded up, so the last minute reads as a minute rather than none.
        let minutes = max(1, Int(ceil(manager.phaseRemaining / 60)))
        let next = manager.currentPhase.next == .stand ? "standing" : "sitting"
        return "\(manager.currentPhase.label)  •  \(minutes)m until \(next)"
    }
}

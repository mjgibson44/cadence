#if os(macOS)
import SwiftUI

/// What the menu bar shows when you click it.
///
/// `MenuBarExtra`'s default `.menu` style can only hold menu items, so the
/// running session was one line of disabled text. In `.window` style it is a
/// real SwiftUI view, and almost nothing here had to be written: the progress
/// bar is `SessionProgressBar`, shared with the in-app bar and the expanded
/// page, and the controls are `sessionControlChips(state:config:)` — a free
/// function rather than a view precisely so its chips stay separate subviews
/// and drop into a layout like this one unchanged.
struct MenuBarPopover: View {
    @Bindable var state: AppState

    /// Narrow enough to read as a menu rather than a window, wide enough for
    /// four control chips on one row.
    private static let width: CGFloat = 320

    var body: some View {
        // With sessions switched off there's nothing to run from here, and
        // no day to end: only the way into the app and out of it.
        let sessions = state.preferences.sessionsEnabled
        VStack(alignment: .leading, spacing: 0) {
            if sessions || state.activeSession != nil {
                Group {
                    if let session = state.activeSession,
                       let config = state.sessionTypeStore.config(for: session.typeId) {
                        running(session: session, config: config)
                    } else {
                        idle
                    }
                }
                .padding(14)

                Rectangle().fill(Theme.divider).frame(height: 1)
            }

            VStack(alignment: .leading, spacing: 0) {
                if !sessions {
                    EmptyView()
                } else if state.isDayEnded {
                    MenuRow(label: "Resume My Day", shortcut: "") {
                        state.resumeDay()
                    }
                } else if state.todayContext.startedAt != nil {
                    // Opens the wrap-up, so it brings the window with it.
                    MenuRow(label: "End My Day", shortcut: "") {
                        state.endDay()
                    }
                }
                MenuRow(label: "Open Lantern", shortcut: "⌘O") {
                    state.bringWindowToFront?()
                }
                MenuRow(label: "Quit Lantern", shortcut: "⌘Q") {
                    NSApp.terminate(nil)
                }
            }
            .padding(.vertical, 6)
        }
        .frame(width: Self.width)
        .background(Theme.background)
        .preferredColorScheme(.dark)
    }

    // MARK: - Running

    private func running(session: Session, config: SessionTypeConfig) -> some View {
        // Reading `remaining` ties the whole block to the timer's tick, the
        // same way the in-app bar does it.
        let _ = state.timerEngine.remaining
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(config.color)
                    .frame(width: 30, height: 30)
                    .overlay {
                        TypeIcon(symbol: config.icon, size: 16)
                            .foregroundStyle(Theme.onFill)
                    }
                Text(config.name)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .scalableTitle()
                Text(sessionClockText(state: state, session: session))
                    .font(.system(size: 17, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(state.isInOvertime ? config.color : Theme.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }

            SessionProgressBar(
                fraction: state.isInOvertime ? 1 : session.progress,
                color: config.color
            )

            HStack(spacing: 8) {
                Text(state.isInOvertime
                     ? "+\(max(1, Int(session.overtime / 60)))m over"
                     : "until \(session.targetEndDate.formatted(.dateTime.hour().minute()))")
                    .font(.system(size: 12.5))
                    .foregroundStyle(state.isInOvertime ? config.color : Theme.textSecondary)
                Spacer(minLength: 8)
                if let posture = postureLabel(config: config) {
                    Text(posture)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .lineLimit(1)

            FlowLayout(spacing: 6) {
                sessionControlChips(state: state, config: config)
            }
            .padding(.top, 3)
        }
    }

    /// "sitting 26m of 50m" — only while the desk clock is actually running,
    /// and only for the types that use it.
    private func postureLabel(config: SessionTypeConfig) -> String? {
        guard config.sitStandEnabled, state.sitStandManager.isActive else { return nil }
        let manager = state.sitStandManager
        let phase = manager.currentPhase
        let elapsed = Int(manager.currentPhaseElapsed / 60)
        let whole = Int((manager.currentPhaseElapsed + manager.phaseRemaining) / 60)
        return "\(phase == .sit ? "sitting" : "standing") \(elapsed)m of \(whole)m"
    }

    // MARK: - Idle

    /// `ActiveSessionBar.idleRow`'s content: what it says, what it suggests,
    /// and the way in.
    private var idle: some View {
        // Quiet while the plan is prompting: the prompt already says it.
        let suggestion = state.showsSuggestions ? state.suggestedNextSession() : nil
        return VStack(alignment: .leading, spacing: 9) {
            Text("No Session Active")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Theme.textPrimary)

            // The same ladder the bar climbs down: 320pt holds the word, the
            // chip and the button only while the type has a short name, and
            // "Recommended" is the part that says least.
            ViewThatFits(in: .horizontal) {
                suggestionRow(suggestion, label: "Recommended", start: "New Session")
                suggestionRow(suggestion, label: nil, start: "New Session")
                suggestionRow(suggestion, label: nil, start: "New")
            }

            if let reason = suggestion?.reason {
                Text(reason)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func suggestionRow(_ suggestion: SessionSuggestion?,
                               label: String?, start: String) -> some View {
        HStack(spacing: 10) {
            if let label {
                Text(label)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            if let suggestion {
                Button {
                    state.startSuggestedSession()
                } label: {
                    HStack(spacing: 6) {
                        TypeIcon(symbol: suggestion.config.icon, size: 12)
                        Text(suggestion.config.name)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .foregroundStyle(Theme.onFill)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(suggestion.config.color)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 8)
            ChipButton(label: start) {
                state.activePanel = .newSession
                state.bringWindowToFront?()
            }
        }
    }
}

/// A row in the popover's command list. `.window` style has no menu items, so
/// the two commands are buttons that look like them — including the highlight
/// on hover a real menu would give for free.
private struct MenuRow: View {
    let label: String
    let shortcut: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(label)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 12)
                Text(shortcut)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isHovered ? Theme.chip.opacity(0.7) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
#endif

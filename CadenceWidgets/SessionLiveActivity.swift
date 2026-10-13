#if os(iOS)
import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// The running session on the Lock Screen, in the Dynamic Island, and — the
/// phone on its side on a charger — filling the screen in StandBy, where it
/// reads from across a desk.
///
/// Every clock here is drawn from an instant, so it runs by itself between
/// the app's updates; the buttons run in the app's process
/// (`SessionActivityCommand`) and change the real session.
struct SessionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SessionActivityAttributes.self) { context in
            SessionActivityView(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(Theme.widgetBackground)
                .activitySystemActionForegroundColor(Theme.textPrimary)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        ActivityChip(state: state, size: 24)
                        Text(state.typeName ?? "Up next")
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ActivityClock(state: state, isStale: context.isStale)
                        .font(.system(size: 22, weight: .semibold))
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        ActivityDetailLine(state: state)
                        ActivityButtons(state: state, large: false)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                ActivityChip(state: state, size: 20)
            } compactTrailing: {
                ActivityClock(state: state, isStale: context.isStale)
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: 56)
                    .foregroundStyle(state.color.color)
            } minimal: {
                ActivityChip(state: state, size: 20)
            }
            .keylineTint(state.color.color)
        }
    }
}

/// The Lock Screen's banner, and StandBy's whole screen.
struct SessionActivityView: View {
    let state: SessionActivityAttributes.ContentState
    let isStale: Bool
    @Environment(\.isActivityFullscreen) private var isFullscreen

    var body: some View {
        if isFullscreen {
            standBy
        } else {
            lockScreen
        }
    }

    private var lockScreen: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ActivityChip(state: state, size: 28)
                Text(state.typeName ?? "Up next: \(state.nextTitle ?? "")")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                ActivityClock(state: state, isStale: isStale)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
            }
            // A row of its own: beside the clock it was cut to "Sitti… sta…",
            // a timer's text keeping room for more digits than it shows.
            ActivityDetailLine(state: state)
            if state.typeName != nil {
                ProgressView(timerInterval: state.startDate...max(state.startDate, state.endDate),
                             countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .progressViewStyle(.linear)
                    .tint(state.color.color)
            }
            ActivityButtons(state: state, large: false)
        }
        .padding(16)
    }

    /// StandBy: the phone on its side on a charger. The system draws the
    /// Lock Screen's space — no more than 160pt tall — scaled up to fill the
    /// screen, so this is laid out at that size: the clock as large as the
    /// height allows, the posture under it, and the buttons as a column of
    /// circles down the side rather than a row that won't fit.
    private var standBy: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    ActivityChip(state: state, size: 18)
                    Text(state.typeName ?? "Up next: \(state.nextTitle ?? "")")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                }
                ActivityClock(state: state, isStale: isStale, alignment: .leading)
                    .font(.system(size: 54, weight: .semibold))
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(Theme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ActivityDetailLine(state: state, size: 13)
                    .minimumScaleFactor(0.8)
            }
            if state.typeName != nil {
                VStack(spacing: 8) {
                    ActivityButtons(state: state, large: true)
                }
                .fixedSize()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

/// The session type's colour block with its icon — the widgets' chip.
private struct ActivityChip: View {
    let state: SessionActivityAttributes.ContentState
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.25)
            .fill(state.typeName == nil ? (state.nextColor ?? state.color).color.opacity(0.35) : state.color.color)
            .frame(width: size, height: size)
            .overlay {
                TypeIcon(symbol: state.icon, size: size * 0.55)
                    .foregroundStyle(Theme.onFill)
            }
    }
}

/// What's left of the session; or, between sessions, how long until what's
/// next. The activity goes stale at that moment and the system draws it
/// again, so past it the clock counts the overtime up instead — with no
/// update from the app, which is asleep by then.
private struct ActivityClock: View {
    let state: SessionActivityAttributes.ContentState
    let isStale: Bool
    /// A timer's text sits at the end of the width it reserves; StandBy
    /// wants it under the type's icon instead.
    var alignment: TextAlignment = .trailing

    var body: some View {
        Group {
            if isStale && state.typeName != nil {
                Text(timerInterval: state.endDate...state.endDate.addingTimeInterval(12 * 3600),
                     countsDown: false)
                    .foregroundStyle(state.color.color)
            } else {
                Text(timerInterval: state.startDate...max(state.startDate, state.endDate), countsDown: true)
            }
        }
        .monospacedDigit()
        .multilineTextAlignment(alignment)
        .lineLimit(1)
    }
}

/// Sitting or standing and how long until the switch; otherwise what's next.
private struct ActivityDetailLine: View {
    let state: SessionActivityAttributes.ContentState
    var size: CGFloat = 13

    var body: some View {
        HStack(spacing: 5) {
            if let since = state.postureSince, let due = state.postureDue, state.typeName != nil {
                Image(systemName: state.isStanding ? "figure.stand" : "chair.fill")
                // Fixed, so the words keep their room and only the timer,
                // last, gives way.
                Text(state.isStanding ? "Standing · sit in" : "Sitting · stand in")
                    .fixedSize()
                Text(timerInterval: since...max(since, due), countsDown: true)
                    .monospacedDigit()
                    .multilineTextAlignment(.leading)
            } else if let next = state.nextTitle, let at = state.nextAt {
                Text(state.typeName == nil ? "At \(at.formatted(date: .omitted, time: .shortened))"
                     : "Then \(next), \(at.formatted(date: .omitted, time: .shortened))")
            } else if state.typeName != nil {
                Text("Until \(state.endDate.formatted(date: .omitted, time: .shortened))")
            }
        }
        .font(.system(size: size, weight: .medium))
        .foregroundStyle(Theme.textSecondary)
        .lineLimit(1)
    }
}

/// Stand up / Sit down, +5 and End — the session row's own controls.
private struct ActivityButtons: View {
    let state: SessionActivityAttributes.ContentState
    let large: Bool

    var body: some View {
        if state.typeName != nil {
            let layout = large
                ? AnyLayout(VStackLayout(spacing: 6))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                if state.posture != nil {
                    Button(intent: SwitchPostureIntent()) {
                        label(state.isStanding ? "Sit down" : "Stand up",
                              icon: state.isStanding ? "chair.fill" : "figure.stand", prominent: true)
                    }
                    .buttonStyle(.plain)
                }
                Button(intent: ExtendSessionIntent()) {
                    label("+5", icon: "plus", prominent: false)
                }
                .buttonStyle(.plain)
                Button(intent: EndActivitySessionIntent()) {
                    label("End", icon: "xmark", prominent: false)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func label(_ title: String, icon: String, prominent: Bool) -> some View {
        if large {
            // StandBy: a column of circles, the icon alone — words don't fit
            // three high in the room it has.
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(prominent ? Theme.onFill : Theme.textPrimary)
                .frame(width: 38, height: 38)
                .background(Circle().fill(prominent ? state.color.color : Theme.chip))
                .accessibilityLabel(title)
        } else {
            Label(title, systemImage: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(prominent ? Theme.onFill : Theme.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(prominent ? state.color.color : Theme.chip))
        }
    }
}
#endif

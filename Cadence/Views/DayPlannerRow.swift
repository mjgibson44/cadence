import SwiftUI

/// Today's planner in one line at the head of the Day page's sessions: whether
/// it's running, and the way to change that — Start when it isn't, Edit and
/// End when it is.
struct DayPlannerStatusRow: View {
    let state: AppState
    var now: Date = Date()

    var body: some View {
        let status = state.dayPlannerStatus(now: now)
        HStack(alignment: .center, spacing: DayLayout.iconGap) {
            Image(systemName: Self.isOn(status) ? "sunrise.fill" : "sunrise")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Self.isOn(status) ? Theme.accent : Theme.textTertiary)
                .frame(width: DayLayout.iconWidth)
            VStack(alignment: .leading, spacing: 2) {
                Text("Day planner")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                Text(Self.detail(status))
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            HStack(spacing: 14) {
                ForEach(actions(status), id: \.title) { action in
                    Button(action.title, action: action.run)
                        .buttonStyle(.plain)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(action.color)
                        .fixedSize()
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private static func isOn(_ status: DayPlannerStatus) -> Bool {
        switch status {
        case .running, .paused, .elsewhere: true
        case .notStarted, .ended: false
        }
    }

    static func detail(_ status: DayPlannerStatus) -> String {
        switch status {
        case .notStarted: "Not running"
        case .running(let minute): "Running until \(TimeFormatting.compactClock(minutesFromMidnight: minute))"
        case .paused(let until): "Paused until \(TimeFormatting.compactClock(of: until))"
        case .ended(let at): "Ended at \(TimeFormatting.compactClock(of: at))"
        case .elsewhere(let device): "Running on your \(device)"
        }
    }

    private struct Action {
        let title: String
        let color: Color
        let run: () -> Void
    }

    private func actions(_ status: DayPlannerStatus) -> [Action] {
        let open = { state.openMorningSheet() }
        switch status {
        case .notStarted:
            return [Action(title: "Start", color: Theme.accent, run: open)]
        case .running, .paused:
            return [Action(title: "Edit", color: Theme.accent, run: open),
                    Action(title: "End", color: Theme.nightBright, run: { state.endDay() })]
        case .ended:
            // Straight back on where the day is run; elsewhere the sheet
            // says that resuming runs it here.
            return [Action(title: "Resume", color: Theme.accent, run: state.holdsDay() && state.preferences.plansDay
                ? { state.resumeDay() } : open)]
        case .elsewhere:
            return state.preferences.runsDayHere
                ? [Action(title: "Take over", color: Theme.accent, run: { state.takeOverDay() })]
                : [Action(title: "Edit", color: Theme.accent, run: open)]
        }
    }
}

/// A tap to start a session of each everyday type at its usual length —
/// Focus, Break, Move, Eat — without the New Session panel. Starting one
/// while another runs switches to it.
struct QuickSessionButtons: View {
    let state: AppState

    var body: some View {
        let types = state.quickSessionTypes
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8),
                                 count: max(1, min(4, types.count))),
                  spacing: 8) {
            ForEach(types) { config in
                QuickSessionButton(config: config, minutes: state.defaultMinutes(for: config)) {
                    state.startQuickSession(config)
                }
            }
        }
    }
}

private struct QuickSessionButton: View {
    let config: SessionTypeConfig
    let minutes: Int
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                TypeIcon(symbol: config.icon, size: 16)
                    .foregroundStyle(config.color)
                Text(config.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(TimeFormatting.durationLabel(minutes: minutes))
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 12)
                .fill(config.color.opacity(isHovered ? 0.24 : 0.14)))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("Start \(config.name) for \(TimeFormatting.durationLabel(minutes: minutes))")
        .accessibilityLabel("Start \(config.name), \(TimeFormatting.durationLabel(minutes: minutes))")
    }
}

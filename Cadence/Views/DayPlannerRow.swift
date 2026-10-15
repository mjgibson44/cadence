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

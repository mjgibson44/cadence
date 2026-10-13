#if os(iOS)
import ActivityKit
import Foundation

/// Starts, updates and ends the one Live Activity — see
/// `SessionActivityAttributes`. Kept alive between sessions while the day is
/// run from this phone, showing what's next: iOS won't let an app in the
/// background start an activity, but it will let it update one, so a session
/// started from a notification's button still lands on the Lock Screen.
final class SessionActivityService {
    private var activity: Activity<SessionActivityAttributes>?
    private var shown: SessionActivityAttributes.ContentState?

    /// Shows `state`, or ends the activity for nil.
    func show(_ state: SessionActivityAttributes.ContentState?) {
        // One left running by an earlier launch is picked back up.
        if activity == nil { activity = Activity<SessionActivityAttributes>.activities.first }
        guard let state else {
            end()
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // Stale the moment its time is up: the system draws it again then,
        // and the clock turns to counting the overtime.
        let content = ActivityContent(state: state, staleDate: state.endDate)
        if let activity, activity.activityState == .active || activity.activityState == .stale {
            guard state != shown else { return }
            shown = state
            Task { await activity.update(content) }
        } else {
            activity = try? Activity.request(attributes: SessionActivityAttributes(), content: content)
            shown = activity == nil ? nil : state
        }
    }

    private func end() {
        shown = nil
        let ending = Activity<SessionActivityAttributes>.activities
        activity = nil
        guard !ending.isEmpty else { return }
        Task {
            for activity in ending { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
#endif

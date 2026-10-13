#if os(iOS)
import ActivityKit
import AppIntents
import Foundation

/// The running session as a Live Activity — on the Lock Screen, in the
/// Dynamic Island, and filling the screen in StandBy when the phone is on its
/// side on a charger.
///
/// Shared by the app, which starts and updates it, and the widget extension,
/// which draws it. Everything is an instant rather than a countdown, as with
/// the widgets: the clocks run themselves, so the activity only needs an
/// update when something actually changes — a switch, +5, standing up.
struct SessionActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// The running session's type; nil between sessions, when only
        /// what's next shows.
        var typeName: String?
        var icon: String
        var color: NamedColor
        var startDate: Date
        var endDate: Date
        var isBreak: Bool
        /// "sit" or "stand" while the sit/stand clock runs.
        var posture: String?
        /// When the current phase began, and when it asks to switch.
        var postureSince: Date?
        var postureDue: Date?
        /// What the plan has next, and when.
        var nextTitle: String?
        var nextAt: Date?
        var nextColor: NamedColor?

        var isStanding: Bool { posture == "stand" }
    }
}

/// The Live Activity's buttons. A `LiveActivityIntent` runs in the app's
/// process — launched in the background if need be — so it acts on the real
/// session, not on a copy the way a widget's tick has to.
enum SessionActivityCommand: String {
    case posture, extend, end

    @MainActor
    static func perform(_ command: SessionActivityCommand) {
        #if !WIDGET_EXTENSION
        AppState.live.handleActivityCommand(command)
        #endif
    }
}

struct SwitchPostureIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Switch Sit / Stand"
    static var isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        SessionActivityCommand.perform(.posture)
        return .result()
    }
}

struct ExtendSessionIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Add Five Minutes"
    static var isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        SessionActivityCommand.perform(.extend)
        return .result()
    }
}

struct EndActivitySessionIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "End Session"
    static var isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        SessionActivityCommand.perform(.end)
        return .result()
    }
}
#endif

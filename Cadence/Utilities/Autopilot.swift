import Foundation

/// Runs the plan: decides, from the plan and what's happening, whether to
/// start, switch or end a session now. Pure, so every rule has a test; the
/// app turns a decision into a countdown you can skip, or just does it.
///
/// It only ever acts on the block under way. The plan is the forecast; this
/// is the one step taken from it at a time.
enum Autopilot {
    enum Level: String, Codable, CaseIterable, Identifiable {
        /// Today's app: nothing planned for you.
        case off
        /// The plan shows what's next; you press Start.
        case suggest
        /// Each block starts itself after a short countdown you can skip.
        case autoStart
        /// Each block starts itself, and says so.
        case fullAuto

        var id: String { rawValue }

        var label: String {
            switch self {
            case .off: "Off"
            case .suggest: "Suggest"
            case .autoStart: "Start with a countdown"
            case .fullAuto: "Start automatically"
            }
        }

        var startsSessions: Bool { self == .autoStart || self == .fullAuto }

        var detail: String {
            switch self {
            case .off: "No morning plan. Every session is started by hand."
            case .suggest: "A plan each morning, and what’s next in the bar. You start each session."
            case .autoStart: "Focus and breaks start themselves after a 30-second countdown you can skip. "
                + "A workout or lunch is due, and starts when you step away."
            case .fullAuto: "Focus and breaks start themselves, with a notification to say so. "
                + "A workout or lunch is due, and starts when you step away."
            }
        }
    }

    struct Situation {
        var now: Date
        var plan: DayPlan
        /// The running session, if any.
        var sessionTypeId: String?
        var sessionEnd: Date?
        /// Someone's at the computer — nothing starts for an empty chair.
        var userPresent: Bool
        /// When the planned day ends.
        var dayEnd: Date
    }

    enum Action: Equatable {
        case none
        case start(PlannedBlock)
        case switchTo(PlannedBlock)
        case end
    }

    /// How early a block may be started — a countdown that lands a few
    /// seconds before the boundary shouldn't miss it.
    static let lead: TimeInterval = 30

    static func decide(_ situation: Situation) -> Action {
        let now = situation.now
        // Somewhere to be, travel time included: stop, and start nothing.
        if situation.plan.blocks.contains(where: {
            $0.eventKind?.isAway == true
                && $0.start.addingTimeInterval(-DayPlanner.travelBuffer) <= now && $0.end > now
        }) {
            return situation.sessionTypeId == nil ? .none : .end
        }

        let due = situation.plan.blocks.first {
            $0.typeId != nil && $0.start <= now.addingTimeInterval(lead) && $0.end > now.addingTimeInterval(60)
        }

        guard let running = situation.sessionTypeId, let runningEnd = situation.sessionEnd else {
            guard let due, situation.userPresent else { return .none }
            return .start(due)
        }

        guard let due else {
            // Past the end of the day with a session still in overtime.
            return runningEnd <= now && now >= situation.dayEnd ? .end : .none
        }
        if due.typeId == running { return .none }
        // A calendar event starting is a fixed point: move to it even
        // mid-session. Anything else waits for the running session's own end
        // — one you started yourself is your call until it's over.
        if due.source == .calendar && due.start <= now.addingTimeInterval(lead) { return .switchTo(due) }
        if runningEnd <= now { return .switchTo(due) }
        return .none
    }
}

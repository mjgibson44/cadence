import Foundation

/// Reads the plan against what's happening: is it nearly time to start,
/// switch or end a session? Pure, so every rule has a test. The app turns the
/// answer into a prompt — it never acts on it by itself.
///
/// It only ever looks at the block under way. The plan is the forecast; this
/// is the one step from it put to you at a time.
enum Autopilot {
    enum Level: String, Codable, CaseIterable, Identifiable {
        /// Today's app: nothing planned for you.
        case off
        /// The plan shows what's next in the bar, and nothing interrupts.
        case suggest
        /// The plan prompts you when it's nearly time for something else —
        /// in front of whatever you're working in — and waits for you to act.
        /// It never switches, starts or ends a session by itself.
        case guide

        var id: String { rawValue }

        var label: String {
            switch self {
            case .off: "Off"
            case .suggest: "Suggest"
            case .guide: "Prompt me"
            }
        }

        var prompts: Bool { self == .guide }

        var detail: String {
            switch self {
            case .off: "No morning plan. Every session is started by hand."
            case .suggest: "A plan each morning, and what’s next in the bar. Nothing interrupts you."
            case .guide: "A plan each morning, and a prompt 30 seconds before each change. "
                + "Nothing switches until you do — a session you keep going stays what it is."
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

    /// How long before a change the prompt comes up.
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

        // The block whose time it is around `moment` — allowing for the plan
        // sitting on five-minute boundaries while sessions end whenever.
        func due(at moment: Date, slack: TimeInterval,
                 where matches: (PlannedBlock) -> Bool = { _ in true }) -> PlannedBlock? {
            situation.plan.blocks.first {
                $0.typeId != nil && $0.start <= moment.addingTimeInterval(slack)
                    && $0.end > moment.addingTimeInterval(60) && matches($0)
            }
        }

        guard let running = situation.sessionTypeId, let runningEnd = situation.sessionEnd else {
            guard let next = due(at: now, slack: lead), situation.userPresent else { return .none }
            return .start(next)
        }

        // A calendar event starting is a fixed point, even mid-session.
        if let event = due(at: now, slack: lead, where: { $0.source == .calendar }), event.typeId != running {
            return .switchTo(event)
        }
        // Otherwise only as your session's own time runs out — or nearly: the
        // prompt comes up a little ahead, so the change is never a surprise.
        // One you started yourself is yours until then.
        guard runningEnd <= now.addingTimeInterval(lead) else { return .none }
        let after = max(now, runningEnd)
        guard let next = due(at: after, slack: lead + DayPlanner.slot) else {
            // Past the end of the day with a session still going.
            return now >= situation.dayEnd ? .end : .none
        }
        return next.typeId == running ? .none : .switchTo(next)
    }
}

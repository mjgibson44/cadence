import Foundation

/// One thing that happened between you and Cadence: something it offered or
/// asked, and what you did about it.
///
/// The session log records what you did. This records the *decisions* around
/// it — which suggestion was on screen when you picked something else, how
/// long a session was planned to run before you ended it, whether a stand-up
/// prompt was taken or snoozed. Learning the shape of a good day needs both,
/// and nothing else keeps the second: a two-minute session you started and
/// abandoned doesn't even reach the session log.
struct PilotEvent: Codable, Equatable, Identifiable {
    enum Kind: Codable, Equatable {
        /// The first sustained use of the computer on a new day. `restObserved`
        /// is false when Cadence wasn't running through the night before, so
        /// it can't tell whether you'd really only just sat down.
        case dayStarted(restObserved: Bool)
        case sessionStarted(typeId: String, plannedSeconds: Int, via: StartSource,
                            suggestedTypeId: String?, suggestedSeconds: Int?)
        /// ±5 minutes on the running session.
        case sessionRetimed(typeId: String, bySeconds: Int)
        /// Every end, including ones too short to be logged (`kept` false).
        case sessionEnded(typeId: String, plannedSeconds: Int, elapsedSeconds: Int,
                          via: EndSource, kept: Bool)
        case posturePrompted(to: PosturePhase)
        /// A switch, and whether it answered a prompt or you got there first.
        case postureSwitched(to: PosturePhase, prompted: Bool)
        /// Dismissed a posture prompt while in `phase` — it asks again in ten
        /// minutes.
        case postureSnoozed(phase: PosturePhase)
        case idleNudgeShown
        /// The nudge went away: to start a session, or just dismissed.
        case idleNudgeClosed(startingSession: Bool)
        case morningShown
        /// The morning sheet answered: the day type it guessed, and what was
        /// chosen — a day type, "different", or "skipped".
        case morningAnswered(guessed: String, answer: String)
        /// A replan moved an anchor you'd seen (to nil: dropped it), and
        /// whether you put it back.
        case planChanged(anchorId: String, fromMinute: Int, toMinute: Int?)
        case planChangeUndone(anchorId: String)
        /// A prompt to start, switch or end, and what became of it — taken
        /// shows up as a session started or ended `via: .autopilot`.
        case pilotOffered(typeId: String)
        case pilotSkipped(typeId: String, snoozed: Bool)
        case pilotPaused(untilMinute: Int)
        /// Came back after time away with no session running, and said what
        /// it was — nil for "neither".
        case awayAnswered(typeId: String?, minutes: Int)
        /// Typing or clicking while a break's overlay was up.
        case breakInterrupted
        /// "End my day", and how many minutes before the planned end it was
        /// (negative when after it).
        case dayEnded(minutesEarly: Int)
        case dayResumed
        /// Take over: the day moved here from another device.
        case dayTakenOver
        /// Another device took the day — `to` is its kind (mac, phone, pad).
        case dayHandedOver(to: String)
    }

    enum StartSource: String, Codable {
        /// Picked in the New Session panel.
        case newSession
        /// Took the recommendation as offered.
        case suggestion
        /// Started by the plan — the first block, as the day was started.
        case plan
        /// Started from the autopilot's prompt.
        case autopilot
    }

    enum EndSource: String, Codable {
        case end
        /// Ended by starting another session.
        case switched
        /// Ended from the + menu on the way to a new one.
        case menu
        /// Ran out while the app was closed, and was banked at its target.
        case expiredWhileClosed
        /// Ended from the autopilot's prompt — to leave for something, or at
        /// the day's end.
        case autopilot
        /// Ended at the last keystroke after you'd gone, or filed afterwards
        /// for time away.
        case away
    }

    var id: UUID
    var at: Date
    var kind: Kind

    init(id: UUID = UUID(), at: Date = Date(), kind: Kind) {
        self.id = id
        self.at = at
        self.kind = kind
    }
}

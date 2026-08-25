import Foundation

/// The sit/stand clock in a form that survives a relaunch and can be handed to
/// another device.
///
/// Every field is a phase marker, a banked total, or an absolute instant —
/// never a countdown. `anchor` is when the current stretch of the phase began
/// running, so any device derives the same remaining time from `Date()` no
/// matter when it picked the record up. Storing the elapsed count instead is
/// what let the Mac and the phone disagree: each began counting from zero the
/// moment it joined the session, or relaunched.
struct PostureState: Codable, Equatable {
    var phase: PosturePhase
    /// When the current stretch of this phase started running; nil while the
    /// clock is stopped.
    var anchor: Date?
    /// Time already banked in this phase before `anchor`.
    var carryOver: TimeInterval
    /// The day's sit/stand totals as of `anchor`.
    var sittingBefore: TimeInterval
    var standingBefore: TimeInterval
    /// True once this phase has asked the user to switch, so a device joining
    /// mid-phase doesn't prompt again for a phase already prompted.
    var promptFired: Bool
    /// Standing seconds already written into the day's stats. Shared so the
    /// device that ends a session doesn't re-record what the other one logged.
    var recordedStanding: TimeInterval
    /// The day this clock belongs to. A record from an earlier day is
    /// discarded rather than applied — its totals are already in stats.
    var day: Date

    static func fresh(day: Date = Date()) -> PostureState {
        PostureState(phase: .sit, anchor: nil, carryOver: 0, sittingBefore: 0,
                     standingBefore: 0, promptFired: false, recordedStanding: 0,
                     day: day)
    }

    /// Seconds run since `anchor`. Clamped at zero: a device whose clock sits
    /// behind the one that wrote the record would otherwise read negative and
    /// wind the timer backwards.
    func runElapsed(at now: Date = Date()) -> TimeInterval {
        guard let anchor else { return 0 }
        return max(0, now.timeIntervalSince(anchor))
    }

    func phaseElapsed(at now: Date = Date()) -> TimeInterval {
        carryOver + runElapsed(at: now)
    }

    func sitting(at now: Date = Date()) -> TimeInterval {
        sittingBefore + (phase == .sit ? runElapsed(at: now) : 0)
    }

    func standing(at now: Date = Date()) -> TimeInterval {
        standingBefore + (phase == .stand ? runElapsed(at: now) : 0)
    }

    var phaseLimit: TimeInterval {
        phase == .sit ? Constants.SitStand.sitDuration : Constants.SitStand.standDuration
    }

    /// Folds the current run into the banked totals and drops the anchor, so
    /// the state is a standing snapshot again with the same numbers.
    mutating func bank(at now: Date = Date()) {
        let run = runElapsed(at: now)
        carryOver += run
        switch phase {
        case .sit: sittingBefore += run
        case .stand: standingBefore += run
        }
        anchor = nil
    }
}

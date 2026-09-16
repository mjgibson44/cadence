import Foundation

/// How long each posture phase runs. Carried by the clock rather than read
/// from settings at the point of use, so the Mac and the phone sharing a
/// session prompt on the same schedule even if only one of them has been
/// told about the new ratio yet.
struct PostureLimits: Equatable {
    var sit: TimeInterval
    var stand: TimeInterval

    static let standard = PostureLimits(sit: Constants.SitStand.sitDuration,
                                        stand: Constants.SitStand.standDuration)

    func limit(for phase: PosturePhase) -> TimeInterval {
        switch phase {
        case .sit: sit
        case .stand: stand
        }
    }
}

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
    /// The ratio this clock is running to. Part of the shared record because
    /// the phase boundaries have to mean the same thing on both devices;
    /// records written before the ratio was settable decode as the defaults.
    var limits: PostureLimits

    static func fresh(day: Date = Date(), limits: PostureLimits = .standard) -> PostureState {
        PostureState(phase: .sit, anchor: nil, carryOver: 0, sittingBefore: 0,
                     standingBefore: 0, promptFired: false, recordedStanding: 0,
                     day: day, limits: limits)
    }

    init(phase: PosturePhase, anchor: Date?, carryOver: TimeInterval,
         sittingBefore: TimeInterval, standingBefore: TimeInterval,
         promptFired: Bool, recordedStanding: TimeInterval, day: Date,
         limits: PostureLimits = .standard) {
        self.phase = phase
        self.anchor = anchor
        self.carryOver = carryOver
        self.sittingBefore = sittingBefore
        self.standingBefore = standingBefore
        self.promptFired = promptFired
        self.recordedStanding = recordedStanding
        self.day = day
        self.limits = limits
    }

    private enum CodingKeys: String, CodingKey {
        case phase, anchor, carryOver, sittingBefore, standingBefore
        case promptFired, recordedStanding, day, sitLimit, standLimit
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        phase = try container.decode(PosturePhase.self, forKey: .phase)
        anchor = try container.decodeIfPresent(Date.self, forKey: .anchor)
        carryOver = try container.decode(TimeInterval.self, forKey: .carryOver)
        sittingBefore = try container.decode(TimeInterval.self, forKey: .sittingBefore)
        standingBefore = try container.decode(TimeInterval.self, forKey: .standingBefore)
        promptFired = try container.decode(Bool.self, forKey: .promptFired)
        recordedStanding = try container.decode(TimeInterval.self, forKey: .recordedStanding)
        day = try container.decode(Date.self, forKey: .day)
        limits = PostureLimits(
            sit: try container.decodeIfPresent(TimeInterval.self, forKey: .sitLimit)
                ?? PostureLimits.standard.sit,
            stand: try container.decodeIfPresent(TimeInterval.self, forKey: .standLimit)
                ?? PostureLimits.standard.stand
        )
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(phase, forKey: .phase)
        try container.encodeIfPresent(anchor, forKey: .anchor)
        try container.encode(carryOver, forKey: .carryOver)
        try container.encode(sittingBefore, forKey: .sittingBefore)
        try container.encode(standingBefore, forKey: .standingBefore)
        try container.encode(promptFired, forKey: .promptFired)
        try container.encode(recordedStanding, forKey: .recordedStanding)
        try container.encode(day, forKey: .day)
        try container.encode(limits.sit, forKey: .sitLimit)
        try container.encode(limits.stand, forKey: .standLimit)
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
        limits.limit(for: phase)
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

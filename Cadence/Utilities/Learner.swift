#if os(macOS)
import Foundation

/// Something learned from your days, with the evidence in words — nothing
/// changes without a sentence saying why.
struct Finding<Value: Equatable>: Equatable {
    var value: Value
    var because: String
    var samples: Int
}

/// What your days of one kind have shown so far.
struct Learning: Equatable {
    /// When you tend to sit down. A suggestion — it moves the working hours.
    var startMinute: Finding<Int>?
    /// The focus length the plan uses today. Applied by itself.
    var focusMinutes: Finding<Int>?
    /// Where each anchor actually happens, by anchor id. Applied by itself,
    /// unless you've said to keep yours.
    var anchorMinutes: [String: Finding<Int>] = [:]
    /// Stand-up prompts: a change to the sitting stretch, in minutes, and why.
    var sitAdjustment: Finding<Int>?
    /// Breaks: a shorter length that might stick, and why.
    var breakMinutes: Finding<Int>?

    static let empty = Learning()
}

/// Learns the shape of a good day from what you actually did — which
/// sessions you finished or cut short, where the workout really happened,
/// which prompts you took — on normal days of one kind only. An office day
/// teaches the office day; a "different" day, a day you waved off, or a day
/// from before any of this existed teaches nothing.
///
/// Plain statistics and one small bandit, so every answer can be explained in
/// a sentence and checked by a test.
enum Learner {
    struct Input {
        var dayType: DayType
        var template: DayTemplate
        var events: [PilotEvent]
        var contexts: [String: DayContext]
        var days: [DailyStats]
        var focusTypeId: String
        var breakTypeId: String?
        var currentFocusMinutes: Int
        var currentBreakMinutes: Int
        var currentSitMinutes: Int
        var today: Date
        var calendar: Calendar = .current
    }

    /// How many normal days back to look.
    static let window = 30
    static let focusArms = [30, 40, 50, 60, 75, 90]

    static func learn(_ input: Input) -> Learning {
        let normalDays = normalDayKeys(input)
        guard !normalDays.isEmpty else { return .empty }
        let events = input.events.filter { normalDays.contains(DayRows.key(for: $0.at)) }
        let sessions = input.days
            .filter { normalDays.contains($0.date) }
            .flatMap(\.sessionLog)
            .filter { !$0.isNote }

        var learning = Learning()
        learning.startMinute = startTime(events, input)
        learning.focusMinutes = focusLength(events, input)
        learning.anchorMinutes = anchorTimes(sessions, input)
        learning.sitAdjustment = posture(events)
        learning.breakMinutes = breaks(events, input)
        return learning
    }

    /// The last `window` days started as this kind of day and not marked
    /// different.
    private static func normalDayKeys(_ input: Input) -> Set<String> {
        let todayKey = DayRows.key(for: input.today)
        var keys: [String] = []
        for context in input.contexts.values {
            guard context.startedAt != nil, !context.isUnusual,
                  context.resolvedDayType == input.dayType, context.dateKey <= todayKey else { continue }
            keys.append(context.dateKey)
        }
        return Set(keys.sorted(by: >).prefix(window))
    }

    private static func dayLabel(_ input: Input) -> String {
        input.dayType == .home ? "home" : "office"
    }

    // MARK: - Start time

    private static func startTime(_ events: [PilotEvent], _ input: Input) -> Finding<Int>? {
        let starts = events.compactMap { event -> Int? in
            guard case .dayStarted(restObserved: true) = event.kind else { return nil }
            return TimeFormatting.minutesFromMidnight(of: event.at)
        }
        guard starts.count >= 5, let median = median(starts) else { return nil }
        let rounded = median / 5 * 5
        return Finding(value: rounded,
                       because: "You’ve sat down around \(TimeFormatting.compactClock(minutesFromMidnight: median)) "
                           + "on your last \(starts.count) \(dayLabel(input)) days",
                       samples: starts.count)
    }

    // MARK: - Focus length

    /// A small bandit over focus lengths. Each length's record: blocks
    /// finished (or run over) count for it, blocks cut short count against
    /// it, and asking for five more minutes counts for the next length up.
    /// Each day draws once from every length's Beta distribution, with the
    /// day as the seed — so the day's plan is stable, the length that's
    /// working wins most days, and a neighbour still gets tried now and then.
    private static func focusLength(_ events: [PilotEvent], _ input: Input) -> Finding<Int>? {
        var wins = [Int: Double](), losses = [Int: Double]()
        func arm(_ seconds: Int) -> Int? {
            let minutes = Double(seconds) / 60
            return focusArms.min { abs(Double($0) - minutes) < abs(Double($1) - minutes) }
                .flatMap { abs(Double($0) - minutes) <= 5 ? $0 : nil }
        }
        var samples = 0
        for event in events {
            switch event.kind {
            case let .sessionEnded(typeId, planned, elapsed, via, _) where typeId == input.focusTypeId:
                guard let length = arm(planned), via != .expiredWhileClosed else { continue }
                let fraction = Double(elapsed) / Double(max(1, planned))
                if fraction >= 0.85 {
                    wins[length, default: 0] += 1
                    samples += 1
                } else if fraction < 0.6, via == .end || via == .switched || via == .menu {
                    losses[length, default: 0] += 1
                    samples += 1
                }
            case let .sessionRetimed(typeId, bySeconds) where typeId == input.focusTypeId && bySeconds > 0:
                // Wanted longer than whatever was running — a vote for longer
                // in general, credited one step up from the current length.
                if let index = focusArms.firstIndex(where: { $0 > input.currentFocusMinutes }) {
                    wins[focusArms[index], default: 0] += 0.5
                }
            default:
                continue
            }
        }
        guard samples >= 5 else { return nil }

        // Your own setting starts ahead, so a few days' noise can't overturn it.
        func alpha(_ length: Int) -> Double {
            1 + (wins[length] ?? 0) + (length == input.currentFocusMinutes ? 2 : 0)
        }
        func beta(_ length: Int) -> Double { 1 + (losses[length] ?? 0) }
        var random = SeededRandom(seed: DayRows.key(for: input.today))
        let draws = focusArms.map { ($0, random.nextBeta(alpha: alpha($0), beta: beta($0))) }
        guard let chosen = draws.max(by: { $0.1 < $1.1 })?.0,
              let best = focusArms.max(by: { alpha($0) / (alpha($0) + beta($0)) < alpha($1) / (alpha($1) + beta($1)) })
        else { return nil }

        let finished = Int(wins[best] ?? 0), cut = Int(losses[best] ?? 0)
        let record = "you finished \(finished) of \(finished + cut) \(best)m blocks"
        let because = chosen == best
            ? "\(best)m focus blocks have worked best: \(record)"
            : "Trying \(chosen)m today to learn — \(best)m has worked best so far (\(record))"
        return Finding(value: chosen, because: because, samples: samples)
    }

    // MARK: - Anchors

    /// Where each anchor with a time actually happened: sessions of its type,
    /// long enough to be it, within two hours of when it's meant to be.
    private static func anchorTimes(_ sessions: [SessionEntry], _ input: Input) -> [String: Finding<Int>] {
        var result: [String: Finding<Int>] = [:]
        for anchor in input.template.anchors {
            guard anchor.typeId != input.focusTypeId, case .at(let ideal) = anchor.timing else { continue }
            let starts = sessions
                .filter { $0.category == anchor.typeId && $0.durationSeconds >= Double(anchor.minMinutes) * 60 }
                .map { TimeFormatting.minutesFromMidnight(of: $0.startDate) }
                .filter { abs($0 - ideal) <= 120 }
            guard starts.count >= 4, let median = median(starts) else { continue }
            let rounded = Int((Double(median) / 5).rounded()) * 5
            guard abs(rounded - ideal) >= 15 else { continue }
            result[anchor.id] = Finding(
                value: rounded,
                because: "\(anchor.name) has usually been at \(TimeFormatting.compactClock(minutesFromMidnight: median)) "
                    + "on your last \(starts.count) \(dayLabel(input)) days",
                samples: starts.count)
        }
        return result
    }

    // MARK: - Posture

    private static func posture(_ events: [PilotEvent]) -> Finding<Int>? {
        var standPrompts = 0, standSnoozed = 0, standEarly = 0, standSwitches = 0
        for event in events {
            switch event.kind {
            case .posturePrompted(to: .stand): standPrompts += 1
            case .postureSnoozed(phase: .sit): standSnoozed += 1
            case .postureSwitched(to: .stand, let prompted):
                standSwitches += 1
                if !prompted { standEarly += 1 }
            default: continue
            }
        }
        if standPrompts >= 8, standSnoozed * 2 >= standPrompts {
            return Finding(value: 10,
                           because: "You’ve put off \(standSnoozed) of \(standPrompts) stand-up prompts — "
                               + "a longer sitting stretch might suit you",
                           samples: standPrompts)
        }
        if standSwitches >= 8, standEarly * 2 >= standSwitches {
            return Finding(value: -10,
                           because: "You’ve stood up before being asked \(standEarly) of \(standSwitches) times — "
                               + "a shorter sitting stretch might suit you",
                           samples: standSwitches)
        }
        return nil
    }

    // MARK: - Breaks

    private static func breaks(_ events: [PilotEvent], _ input: Input) -> Finding<Int>? {
        guard let breakType = input.breakTypeId, input.currentBreakMinutes > 5 else { return nil }
        var started = 0, missed = 0
        for event in events {
            switch event.kind {
            case .sessionStarted(let typeId, _, _, _, _) where typeId == breakType: started += 1
            case .breakInterrupted: missed += 1
            case .pilotSkipped(let typeId, _) where typeId == breakType: missed += 1
            default: continue
            }
        }
        guard started + missed >= 6, missed * 2 >= started + missed else { return nil }
        let shorter = max(5, input.currentBreakMinutes - 5)
        return Finding(value: shorter,
                       because: "\(missed) of your last \(started + missed) breaks were skipped or typed through — "
                           + "shorter ones might stick",
                       samples: started + missed)
    }

    // MARK: - Helpers

    private static func median(_ values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }
}

/// A small, seedable generator — the same day always draws the same focus
/// length, so the plan doesn't change its mind on every replan.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: String) {
        // FNV-1a over the seed's bytes.
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in seed.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        state = hash
    }

    /// SplitMix64.
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    mutating func nextUnit() -> Double {
        Double(next() >> 11) / Double(1 << 53)
    }

    /// A Beta draw, as the ratio of two Gamma draws.
    mutating func nextBeta(alpha: Double, beta: Double) -> Double {
        let x = nextGamma(alpha), y = nextGamma(beta)
        return x / (x + y)
    }

    /// Marsaglia–Tsang, boosted for shapes under one.
    private mutating func nextGamma(_ shape: Double) -> Double {
        if shape < 1 {
            return nextGamma(shape + 1) * pow(max(nextUnit(), .leastNonzeroMagnitude), 1 / shape)
        }
        let d = shape - 1.0 / 3.0
        let c = 1 / (9 * d).squareRoot()
        while true {
            var x: Double, v: Double
            repeat {
                x = nextNormal()
                v = 1 + c * x
            } while v <= 0
            v = v * v * v
            let u = nextUnit()
            if u < 1 - 0.0331 * x * x * x * x { return d * v }
            if log(max(u, .leastNonzeroMagnitude)) < 0.5 * x * x + d * (1 - v + log(v)) { return d * v }
        }
    }

    /// Box–Muller.
    private mutating func nextNormal() -> Double {
        let u1 = max(nextUnit(), .leastNonzeroMagnitude), u2 = nextUnit()
        return (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }
}
#endif

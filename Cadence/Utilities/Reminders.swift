import Foundation

/// A prompt worked out ahead of time, for a device that can't look at the
/// clock while it's put away.
///
/// The Mac keeps time all day and puts each prompt up as it comes due. The
/// phone stops running a few seconds after it's locked, so everything it
/// would have said has to be handed to the system beforehand, as notifications
/// at set times — and worked out again whenever the session, the sit/stand
/// clock or the plan changes. This is that working out: a pure function of
/// the day as it stands, so it can be tested without a phone.
struct Reminder: Equatable {
    enum Kind: String {
        /// The running session's time is up.
        case sessionEnd
        /// Time to stand up, or to sit down.
        case posture
        /// The plan's next change: start, switch, or leave.
        case plan
        /// The planned end of the day.
        case dayEnd
    }

    /// What answering it from the notification does.
    enum Action: String {
        case start, switchTo, end, dayEnd, stand, sit, none
    }

    /// Stable for the same prompt as the day is worked out again — the
    /// block's, the session's or the phase's — so one about to fire can be
    /// left to fire rather than replaced.
    var id: String
    var kind: Kind
    var fireDate: Date
    var title: String
    var body: String
    var action: Action
    /// For a plan prompt: the type it starts and when its block ends.
    var typeId: String?
    var blockEnd: Date?
    /// For a plan prompt about one of the ideal day's anchors: which, so the
    /// notification can offer Skip and Not today.
    var anchorId: String? = nil
}

enum Reminders {
    struct Input {
        var now: Date
        /// The session running on this device.
        var session: Session?
        /// The sit/stand clock, while it's running.
        var posture: PostureState?
        /// Today's plan, when this device runs the day and prompts through it.
        var plan: DayPlan?
        var dayEnd: Date?
        /// Prompts held off until then: +10m, Skip, or a pause.
        var quietUntil: Date?
        /// The name a session type goes by.
        var typeName: (String) -> String?
        /// Somewhere you leave for — a workout, lunch — rather than a block
        /// you work through.
        var isDeparture: (PlannedBlock) -> Bool = { _ in false }
    }

    /// More would only be replaced before most of them fired; the system
    /// keeps 64 for an app.
    static let limit = 24
    /// How finely the plan is walked forward. The autopilot's own lead.
    static let step: TimeInterval = Autopilot.lead

    static func make(_ input: Input) -> [Reminder] {
        var reminders = planReminders(input)
        if let posture = postureReminder(input) { reminders.append(posture) }
        // The session's own end, unless the plan already says what's next
        // at that moment — one notification, not two.
        if let session = input.session, session.targetEndDate > input.now,
           !reminders.contains(where: { $0.kind == .plan && abs($0.fireDate.timeIntervalSince(session.targetEndDate)) < 90 }) {
            let name = input.typeName(session.typeId) ?? "Your session"
            reminders.append(Reminder(
                id: "session-end-\(Int(session.startDate.timeIntervalSince1970))",
                kind: .sessionEnd, fireDate: session.targetEndDate,
                title: "\(name) is done",
                body: "It keeps going until you end it.",
                action: .end))
        }
        return Array(reminders.sorted { $0.fireDate < $1.fireDate }.prefix(limit))
    }

    /// The moment the running phase reaches its limit, unless it has already
    /// asked — the app says so itself while it's open.
    static func postureReminder(_ input: Input) -> Reminder? {
        guard let posture = input.posture, let anchor = posture.anchor, !posture.promptFired else { return nil }
        let fire = anchor.addingTimeInterval(posture.phaseLimit - posture.carryOver)
        guard fire > input.now else { return nil }
        let next = posture.phase.next
        let body: String
        switch next {
        case .stand: body = "Stand up and stretch — your sitting phase is done."
        case .sit: body = "You can sit down now. Nice work standing."
        }
        return Reminder(id: "posture-\(next.rawValue)-\(Int(anchor.timeIntervalSince1970))",
                        kind: .posture, fireDate: fire,
                        title: next == .stand ? "Time to stand" : "Time to sit", body: body,
                        action: next == .stand ? .stand : .sit)
    }

    /// Walks the day forward from now as the autopilot would see it, taking
    /// each change it would prompt for as made, and notes where it would
    /// speak. Prompts the app is already showing are left to the app.
    static func planReminders(_ input: Input) -> [Reminder] {
        guard let plan = input.plan, !plan.blocks.isEmpty else { return [] }
        let horizon = min(input.dayEnd ?? input.now.addingTimeInterval(16 * 3600),
                          input.now.addingTimeInterval(16 * 3600))
        var running = input.session?.typeId
        var runningEnd = input.session?.targetEndDate
        var reminders: [Reminder] = []

        func decide(at moment: Date) -> Autopilot.Action {
            Autopilot.decide(Autopilot.Situation(
                now: moment, plan: plan, sessionTypeId: running, sessionEnd: runningEnd,
                userPresent: true, dayEnd: input.dayEnd ?? horizon))
        }
        // Whatever's due now is the app's to say.
        var last = key(decide(at: input.now))

        var moment = input.now.addingTimeInterval(step)
        while moment < horizon, reminders.count < limit {
            defer { moment = moment.addingTimeInterval(step) }
            if let quiet = input.quietUntil, moment < quiet {
                // Snoozed: what's due when the quiet ends is news again,
                // even if it was already due before.
                last = key(.none)
                continue
            }
            let action = decide(at: moment)
            let current = key(action)
            defer { last = current }
            guard current != last else { continue }
            switch action {
            case .none:
                continue
            case .start(let block), .switchTo(let block):
                guard let typeId = block.typeId else { continue }
                let name = input.typeName(typeId) ?? block.title
                // When it's due: an event's start, the running session's own
                // end, or the block's start.
                let due: Date
                if block.source == .calendar {
                    due = block.start
                } else {
                    due = runningEnd.map { max($0, moment) } ?? block.start
                }
                let fire = max(moment, min(due, block.end))
                let isSwitch = running != nil
                reminders.append(Reminder(
                    id: "plan-\(block.id)",
                    kind: .plan, fireDate: fire,
                    title: title(for: block, name: name, input: input),
                    body: body(for: block, running: running.flatMap(input.typeName), input: input),
                    action: isSwitch ? .switchTo : .start,
                    typeId: typeId, blockEnd: block.end,
                    anchorId: block.anchorId))
                // Taken as offered, for what comes after.
                running = typeId
                runningEnd = block.end
            case .end:
                let leaving = plan.blocks.first {
                    $0.eventKind?.isAway == true
                        && $0.start.addingTimeInterval(-DayPlanner.travelBuffer) <= moment && $0.end > moment
                }
                guard let leaving else { continue }
                reminders.append(Reminder(
                    id: "plan-leave-\(leaving.id)",
                    kind: .plan, fireDate: moment,
                    title: "Time to leave for “\(leaving.title)”",
                    body: running.flatMap(input.typeName).map { "\($0) keeps going until you end it." } ?? "",
                    action: .end))
                running = nil
                runningEnd = nil
            }
        }

        if let dayEnd = input.dayEnd, dayEnd > input.now,
           input.quietUntil.map({ $0 <= dayEnd }) ?? true {
            reminders.append(Reminder(
                id: "day-end",
                kind: .dayEnd, fireDate: dayEnd,
                title: "Your day is done",
                body: "Wrap up whenever you’re ready.",
                action: .dayEnd))
        }
        return reminders
    }

    private static func key(_ action: Autopilot.Action) -> String {
        switch action {
        case .none: "none"
        case .end: "end"
        case .start(let block): "start-\(block.typeId ?? "")-\(block.id)"
        case .switchTo(let block): "switch-\(block.typeId ?? "")-\(block.id)"
        }
    }

    private static func title(for block: PlannedBlock, name: String, input: Input) -> String {
        if input.isDeparture(block) { return "\(block.title) is due" }
        switch block.source {
        case .rest: return "Time for a break"
        case .calendar: return "\(block.title) is starting"
        case .anchor, .focus: return "Time for \(name.lowercased())"
        }
    }

    private static func body(for block: PlannedBlock, running: String?, input: Input) -> String {
        let until = TimeFormatting.compactClock(of: block.end)
        if let running { return "\(running) keeps going until you switch. Planned until \(until)." }
        if input.isDeparture(block) { return "Go when you’re ready." }
        return "Planned until \(until)."
    }
}

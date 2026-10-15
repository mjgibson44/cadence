import Foundation

/// One stretch of the planned day.
struct PlannedBlock: Codable, Equatable, Identifiable {
    enum Source: String, Codable {
        /// From the calendar: a meeting, an appointment, a focus hold.
        case calendar
        /// One of the ideal day's anchors: a workout, lunch.
        case anchor
        /// Focus filling the time between.
        case focus
        /// The break after a block of focus.
        case rest
    }

    /// Stable across replans — the anchor's id, the event's, or the fill's
    /// start — so a block that moves reads as moved, not replaced.
    var id: String
    var start: Date
    var end: Date
    /// The session type it runs as; nil for time away, which has none.
    var typeId: String?
    var title: String
    var source: Source
    /// For calendar blocks, what kind of event it is.
    var eventKind: CalendarEventKind?

    var minutes: Int { Int((end.timeIntervalSince(start) / 60).rounded()) }

    /// The ideal day's anchor this block places — "workout" — or nil for
    /// anything else.
    var anchorId: String? {
        source == .anchor && id.hasPrefix("anchor-") ? String(id.dropFirst("anchor-".count)) : nil
    }
}

/// Something the planner wants you to know: an anchor that had to move well
/// away from its time, or couldn't be fitted at all.
struct PlanNote: Equatable, Identifiable {
    var id: String
    var text: String
}

/// An anchor you'd already seen that the latest replan moved or dropped, and
/// why — so the plan never changes behind your back.
struct PlanChange: Equatable {
    var anchorId: String
    var name: String
    var from: Date
    /// Nil when there's no room for it any more.
    var to: Date?
    /// "because “Design review” was added", or empty when nothing in
    /// particular is to blame.
    var reason: String

    var message: String {
        let suffix = reason.isEmpty ? "" : " " + reason
        guard let to else { return "No room for \(name) any more" + suffix }
        return "Moved \(name) \(TimeFormatting.compactClock(of: from)) → \(TimeFormatting.compactClock(of: to))" + suffix
    }
}

struct DayPlan: Equatable {
    var blocks: [PlannedBlock]
    var notes: [PlanNote]

    static let empty = DayPlan(blocks: [], notes: [])

    /// The block under way at `date`, or the next to start after it.
    func block(at date: Date) -> PlannedBlock? {
        blocks.first { $0.end > date }
    }
}

/// Turns the ideal day and today's calendar into a plan for the rest of the
/// day. Pure and `Date`-injected, like `PostureState`, so every rule here has
/// a test.
///
/// It re-plans from scratch every time rather than repairing a stored
/// schedule. That's the lesson of the old auto mode, which kept a schedule
/// and shuffled it: the plan is a forecast, and a forecast is recomputed.
///
/// Anchors are placed by trying every five-minute slot they could take — at
/// full length or squeezed — and scoring each: distance from the ideal time
/// (cheap inside its flexibility, dear outside it), being squeezed, leaving a
/// sliver too short to use on either side, and moving from where the last
/// plan had it. The last one is what keeps a replan calm: an anchor you've
/// already seen stays put unless something is actually in its way. Focus and
/// breaks then fill what's left.
enum DayPlanner {
    struct Event: Equatable {
        var id: String
        var title: String
        var start: Date
        var end: Date
        var kind: CalendarEventKind
        /// The session type the event runs as, if you're at the computer for it.
        var typeId: String?
    }

    struct Input {
        var template: DayTemplate
        /// Any moment in the day being planned.
        var day: Date
        var now: Date
        var events: [Event] = []
        /// Anchor session types already taken care of today — logged, running,
        /// or on the calendar — with when that ends, so what follows an anchor
        /// can follow it.
        var satisfied: [String: Date] = [:]
        /// The running session holds the time until its end.
        var busyUntil: Date?
        /// Focus ran — or is running — right up to this moment, so the time
        /// after it starts with a break rather than more focus. Without it,
        /// every replan behind a running focus session laid out more focus,
        /// and the autopilot never found a break to move to.
        var precedingFocusUntil: Date?
        var focusTypeId = "focus"
        var breakTypeId: String? = "break"
        var focusMinutes = 50
        var breakMinutes = 10
        /// The last plan, so anchors don't jump about between replans.
        var previous: DayPlan?
        /// Off for a day that isn't following the usual path: the calendar is
        /// still planned around, but no focus or breaks are laid out.
        var fillsGaps = true
        /// Anchors held where you put them back with Undo — placed at that
        /// time whatever else is there, since keeping it was your call.
        var pins: [String: Date] = [:]
        /// Anchors skipped for now: placed no earlier than this, so the plan
        /// keeps finding them room later in the day.
        var notBefore: [String: Date] = [:]
        var calendar: Calendar = .current
    }

    static let slot: TimeInterval = 5 * 60
    /// Either side of anything you have to leave for.
    static let travelBuffer: TimeInterval = 15 * 60
    /// Free time shorter than this isn't worth a block.
    static let minUsefulMinutes = 15

    /// How early before an event a session can start and still be the one
    /// for it — joining a minute or two early is still the meeting.
    static let attendSlack: TimeInterval = 10 * 60

    /// The events as they really stand: one whose session was started for it
    /// and has since ended — the meeting that finished early — is over when
    /// the session ended, not when the calendar said. Without this the plan
    /// held the rest of its slot empty, and there was nothing to do next
    /// until the calendar's end came round. An event still being attended,
    /// or not yet, stands as booked.
    static func attended(_ events: [Event], log: [SessionEntry], runningTypeId: String?) -> [Event] {
        events.map { event in
            guard let typeId = event.typeId, typeId != runningTypeId else { return event }
            let left = log
                .filter { !$0.isNote && $0.category == typeId
                    && $0.startDate >= event.start.addingTimeInterval(-attendSlack)
                    && $0.startDate < event.end }
                .map(\.endDate)
                .max()
            guard let left, left < event.end else { return event }
            var ended = event
            ended.end = max(event.start, left)
            return ended
        }
    }

    static func plan(_ input: Input) -> DayPlan {
        var planner = Run(input)
        return planner.run()
    }

    /// The first anchor, still to come, that moved ten minutes or more between
    /// two plans or dropped out of the new one — with what's to blame: a new
    /// event, an event it had to clear, or the running session. One that left
    /// because it's been done — Lunch, once an Eat session starts — isn't
    /// news: `satisfied` is the planner's own list of those.
    static func change(from old: DayPlan, to new: DayPlan, now: Date,
                       busyUntil: Date? = nil, satisfied: [String: Date] = [:]) -> PlanChange? {
        let oldEvents = Set(old.blocks.filter { $0.source == .calendar }.map(\.id))
        for before in old.blocks where before.source == .anchor && before.start > now {
            let after = new.blocks.first { $0.id == before.id }
            if let after, abs(after.start.timeIntervalSince(before.start)) < 10 * 60 { continue }
            if after == nil, let typeId = before.typeId, satisfied[typeId] != nil { continue }
            let clashing = new.blocks.filter {
                $0.source == .calendar && $0.start < before.end && $0.end > before.start
            }
            let reason: String
            if let added = clashing.first(where: { !oldEvents.contains($0.id) }) {
                reason = "because “\(added.title)” was added"
            } else if let clash = clashing.first {
                reason = "to make room for “\(clash.title)”"
            } else if let busyUntil, busyUntil > before.start {
                reason = "because your session runs until \(TimeFormatting.compactClock(of: busyUntil))"
            } else {
                reason = ""
            }
            return PlanChange(anchorId: before.id.replacingOccurrences(of: "anchor-", with: ""),
                              name: before.title, from: before.start, to: after?.start, reason: reason)
        }
        return nil
    }

    /// One planning pass: a grid of five-minute slots from now to the end of
    /// the day, marked busy as things are placed on it.
    private struct Run {
        let input: Input
        let midnight: Date
        let dayEnd: Date
        let gridStart: Date
        let slotCount: Int
        var busy: [Bool]
        var blocks: [PlannedBlock] = []
        var notes: [PlanNote] = []
        /// Where each anchor ended up, or when its satisfied session ends.
        var anchorEnds: [String: Date] = [:]

        init(_ input: Input) {
            self.input = input
            midnight = input.calendar.startOfDay(for: input.day)
            dayEnd = midnight.addingTimeInterval(Double(input.template.endMinute) * 60)
            // From the five minutes under way, so the block that should be
            // running now is in the plan — the one the autopilot moves to.
            // There's no earlier bound: the day starts when you start it, so
            // up at six, the plan starts at six.
            let offset = (input.now.timeIntervalSince(midnight) / DayPlanner.slot).rounded(.down)
            gridStart = midnight.addingTimeInterval(offset * DayPlanner.slot)
            slotCount = max(0, Int(dayEnd.timeIntervalSince(gridStart) / DayPlanner.slot))
            busy = [Bool](repeating: false, count: slotCount)
        }

        mutating func run() -> DayPlan {
            placeCalendar()
            if let until = input.busyUntil { mark(from: gridStart, to: until) }
            placeAnchors()
            if input.fillsGaps { fill() }
            return DayPlan(blocks: blocks.sorted { $0.start < $1.start }, notes: notes)
        }

        // MARK: Grid

        func time(_ slotIndex: Int) -> Date {
            gridStart.addingTimeInterval(Double(slotIndex) * DayPlanner.slot)
        }

        func slotIndex(_ date: Date, roundingUp: Bool) -> Int {
            let raw = date.timeIntervalSince(gridStart) / DayPlanner.slot
            return Int(roundingUp ? raw.rounded(.up) : raw.rounded(.down))
        }

        mutating func mark(from start: Date, to end: Date) {
            let first = max(0, slotIndex(start, roundingUp: false))
            let last = min(slotCount, slotIndex(end, roundingUp: true))
            guard first < last else { return }
            for index in first..<last { busy[index] = true }
        }

        func isFree(_ start: Int, _ length: Int) -> Bool {
            guard start >= 0, length > 0, start + length <= slotCount else { return false }
            return !busy[start..<(start + length)].contains(true)
        }

        // MARK: Calendar

        mutating func placeCalendar() {
            for event in input.events where event.kind != .ignored && event.end > input.now {
                blocks.append(PlannedBlock(
                    id: "event-\(event.id)", start: event.start, end: event.end,
                    typeId: event.typeId, title: event.title,
                    source: .calendar, eventKind: event.kind))
                let buffer = event.kind.isAway ? DayPlanner.travelBuffer : 0
                mark(from: event.start.addingTimeInterval(-buffer),
                     to: event.end.addingTimeInterval(buffer))
            }
        }

        // MARK: Anchors

        mutating func placeAnchors() {
            let anchors = input.template.anchors
            for anchor in anchors {
                if let end = input.satisfied[anchor.typeId] { anchorEnds[anchor.id] = end }
            }
            // One that would finish the day isn't a block: the day's end is
            // the finish, and focus runs up to it.
            let pending = anchors.filter { input.satisfied[$0.typeId] == nil && $0.timing != .atEnd }
            // The anchors with a time first, then those that follow another.
            let order = pending.filter { if case .at = $0.timing { true } else { false } }
                + pending.filter { if case .after = $0.timing { true } else { false } }
            for anchor in order { place(anchor) }
        }

        /// Where an anchor would ideally start, and whether it may also go
        /// earlier than that (an anchor that follows another may not).
        func target(for anchor: DayAnchor) -> (ideal: Date, mayBeEarlier: Bool)? {
            switch anchor.timing {
            case .at(let minute):
                return (midnight.addingTimeInterval(Double(minute) * 60), true)
            case .atEnd:
                return nil
            case .after(let parentId):
                // After where the other one landed — unless that was before
                // now (a workout done at 7 shouldn't put lunch at 7:45), in
                // which case after where it would ideally have been.
                if let end = anchorEnds[parentId], end >= gridStart { return (end, false) }
                guard let parent = input.template.anchors.first(where: { $0.id == parentId }),
                      case .at(let minute) = parent.timing else {
                    return (midnight.addingTimeInterval(12 * 60 * 60), true)
                }
                return (midnight.addingTimeInterval(Double(minute + parent.minutes) * 60), true)
            }
        }

        mutating func place(_ anchor: DayAnchor) {
            guard slotCount > 0 else { return }
            if let pin = input.pins[anchor.id], pin >= gridStart {
                let start = max(0, slotIndex(pin, roundingUp: false))
                let length = min(anchor.minutes / 5, slotCount - start)
                guard length > 0 else { return }
                for index in start..<(start + length) { busy[index] = true }
                anchorEnds[anchor.id] = time(start + length)
                blocks.append(PlannedBlock(id: "anchor-\(anchor.id)", start: time(start),
                                           end: time(start + length), typeId: anchor.typeId,
                                           title: anchor.name, source: .anchor))
                return
            }
            guard let target = target(for: anchor) else { return }
            let flex = Double(anchor.flexibility.rawValue)
            let previous = input.previous?.blocks.first { $0.id == "anchor-\(anchor.id)" }
            let lengths = Array(Set([anchor.minutes, anchor.minMinutes])).sorted(by: >)

            var best: (start: Int, length: Int, cost: Double, displaced: Bool)?
            for minutes in lengths {
                let length = max(1, minutes / 5)
                for start in 0...max(0, slotCount - length) where isFree(start, length) {
                    let begins = time(start)
                    if !target.mayBeEarlier && begins < target.ideal { continue }
                    if let earliest = input.notBefore[anchor.id], begins < earliest { continue }
                    let distance = abs(begins.timeIntervalSince(target.ideal)) / 60
                    let displaced = distance > flex
                    var cost = displaced ? flex * 0.5 + (distance - flex) * 3 : distance * 0.5
                    if minutes < anchor.minutes { cost += 40 }
                    cost += slivers(around: start, length: length) * 25
                    if let previous {
                        cost += abs(begins.timeIntervalSince(previous.start)) / 60 * 0.3
                    }
                    if best == nil || cost < best!.cost {
                        best = (start, length, cost, displaced)
                    }
                }
            }

            guard let best else {
                // Same rule as below: a clash is news, the day running out
                // after a late start isn't.
                if target.ideal >= gridStart {
                    notes.append(PlanNote(id: anchor.id, text: "No room for \(anchor.name) today."))
                }
                return
            }
            let start = time(best.start)
            let end = time(best.start + best.length)
            for index in best.start..<(best.start + best.length) { busy[index] = true }
            anchorEnds[anchor.id] = end
            blocks.append(PlannedBlock(id: "anchor-\(anchor.id)", start: start, end: end,
                                       typeId: anchor.typeId, title: anchor.name, source: .anchor))
            // Worth saying only when something was in the way. An ideal time
            // that has simply gone by — starting the day late — explains
            // itself, and the plan's own row already says where it went.
            if best.displaced, target.ideal >= gridStart {
                let ideal = TimeFormatting.compactClock(of: target.ideal)
                let actual = TimeFormatting.compactClock(of: start)
                notes.append(PlanNote(id: anchor.id,
                                      text: "\(anchor.name) is at \(actual) — there was no room around \(ideal)."))
            }
        }

        /// How many unusably short gaps a block here would leave either side
        /// of it, inside the free stretch it sits in.
        func slivers(around start: Int, length: Int) -> Double {
            let minimum = DayPlanner.minUsefulMinutes / 5
            var before = 0
            var index = start - 1
            while index >= 0 && !busy[index] { before += 1; index -= 1 }
            var after = 0
            index = start + length
            while index < slotCount && !busy[index] { after += 1; index += 1 }
            return Double((before > 0 && before < minimum ? 1 : 0) + (after > 0 && after < minimum ? 1 : 0))
        }

        // MARK: Fill

        /// Focus in blocks of the preferred length with a break after each,
        /// through every free stretch long enough to use. Each stretch starts
        /// fresh: whatever came before it — a meeting, lunch — was a break
        /// from focus too. What's left at a stretch's end too short for a
        /// break and more focus goes to the focus before it, rather than
        /// sitting in the plan as ten minutes free.
        mutating func fill() {
            let minimum = DayPlanner.minUsefulMinutes / 5
            let focusLength = max(minimum, input.focusMinutes / 5)
            let breakLength = max(1, input.breakMinutes / 5)
            let focusEndsAt = input.precedingFocusUntil.map { slotIndex($0, roundingUp: true) }
            var index = 0
            while index < slotCount {
                guard !busy[index] else { index += 1; continue }
                var runEnd = index
                while runEnd < slotCount && !busy[runEnd] { runEnd += 1 }

                var cursor = index
                // Carrying on straight from focus: a break comes first. When
                // focus stopped partway through the five minutes under way,
                // the break starts now and runs that much longer — so it's
                // there to take at once, and still its full length.
                var focusedLast = focusEndsAt.map { abs(index - $0) <= 1 } ?? false
                var breakHeadStart = focusedLast ? max(0, (focusEndsAt ?? index) - cursor) : 0
                while runEnd - cursor >= minimum {
                    if focusedLast, let breakType = input.breakTypeId {
                        let length = breakLength + breakHeadStart
                        breakHeadStart = 0
                        // A break only when there's focus to come back to.
                        guard runEnd - cursor >= length + minimum else { break }
                        append(.rest, typeId: breakType, title: "Break", from: cursor, length: length)
                        cursor += length
                        focusedLast = false
                    } else {
                        let length = min(focusLength, runEnd - cursor)
                        append(.focus, typeId: input.focusTypeId, title: "Focus", from: cursor, length: length)
                        cursor += length
                        focusedLast = true
                    }
                }
                if cursor < runEnd, let last = blocks.indices.last,
                   blocks[last].source == .focus, blocks[last].end == time(cursor) {
                    blocks[last].end = time(runEnd)
                }
                index = runEnd
            }
        }

        mutating func append(_ source: PlannedBlock.Source, typeId: String, title: String,
                             from start: Int, length: Int) {
            let begins = time(start)
            let minute = Int(begins.timeIntervalSince(midnight) / 60)
            blocks.append(PlannedBlock(id: "\(source.rawValue)-\(minute)", start: begins,
                                       end: time(start + length), typeId: typeId,
                                       title: title, source: source))
        }
    }
}

import XCTest
@testable import Cadence

final class DayPlannerTests: XCTestCase {

    private let calendar = Calendar.current
    private var today: Date { calendar.startOfDay(for: Date()) }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: today)!
    }

    /// The home day as shipped, started at 8: finishing at 4:30, workout at 11
    /// (±30m, an hour), lunch after it (45m); 50m focus and 10m breaks.
    private func plan(now: Date? = nil, events: [DayPlanner.Event] = [],
                      satisfied: [String: Date] = [:], busyUntil: Date? = nil,
                      previous: DayPlan? = nil,
                      template: DayTemplate = .defaults(for: .home),
                      fillsGaps: Bool = true) -> DayPlan {
        DayPlanner.plan(DayPlanner.Input(
            template: template, day: today, now: now ?? at(8), events: events,
            satisfied: satisfied, busyUntil: busyUntil, previous: previous, fillsGaps: fillsGaps))
    }

    private func block(_ id: String, in plan: DayPlan) -> PlannedBlock? {
        plan.blocks.first { $0.id == id }
    }

    private func event(_ title: String, _ start: Date, _ end: Date,
                       _ kind: CalendarEventKind = .meeting, typeId: String? = "meeting") -> DayPlanner.Event {
        DayPlanner.Event(id: title, title: title, start: start, end: end, kind: kind, typeId: typeId)
    }

    private func assertNoOverlaps(_ plan: DayPlan, file: StaticString = #filePath, line: UInt = #line) {
        let sorted = plan.blocks.sorted { $0.start < $1.start }
        for (a, b) in zip(sorted, sorted.dropFirst()) {
            XCTAssertLessThanOrEqual(a.end, b.start, "\(a.title) overlaps \(b.title)", file: file, line: line)
        }
    }

    // MARK: - The ideal day, with nothing in the way

    func testAnEmptyCalendarGetsTheIdealDay() throws {
        let plan = plan()
        assertNoOverlaps(plan)
        XCTAssertTrue(plan.notes.isEmpty)

        let workout = try XCTUnwrap(block("anchor-workout", in: plan))
        XCTAssertEqual(workout.start, at(11))
        XCTAssertEqual(workout.end, at(12))
        let lunch = try XCTUnwrap(block("anchor-lunch", in: plan))
        XCTAssertEqual(lunch.start, at(12))
        XCTAssertEqual(lunch.minutes, 45)
        // The end of the day is a time to stop, not a session: focus runs
        // right up to it.
        let last = try XCTUnwrap(plan.blocks.last)
        XCTAssertEqual(last.source, .focus)
        XCTAssertEqual(last.end, at(16, 30))

        // The morning is focus and breaks from 8:00.
        let first = try XCTUnwrap(plan.blocks.first)
        XCTAssertEqual(first.start, at(8))
        XCTAssertEqual(first.source, .focus)
        XCTAssertEqual(first.minutes, 50)
        XCTAssertEqual(plan.blocks[1].source, .rest)
        XCTAssertEqual(plan.blocks[1].minutes, 10)
    }

    /// The day starts when it's started: up at ten to six, the plan starts
    /// then, not at some hour set in advance.
    func testAnEarlyStartIsPlannedFromThen() throws {
        let plan = plan(now: at(5, 50))
        assertNoOverlaps(plan)
        let first = try XCTUnwrap(plan.blocks.first)
        XCTAssertEqual(first.start, at(5, 50))
        XCTAssertEqual(first.source, .focus)
        // The anchors keep their times, and the day still finishes as usual.
        XCTAssertEqual(try XCTUnwrap(block("anchor-workout", in: plan)).start, at(11))
        XCTAssertEqual(try XCTUnwrap(plan.blocks.last).end, at(16, 30))
    }

    /// Minutes left at the end of a stretch, too few for a break and more
    /// focus, go to the focus before them instead of sitting free.
    func testALeftoverTooShortToUseGoesToTheFocusBeforeIt() throws {
        for (end, expected) in [(at(9, 10), 70), (at(9, 20), 80)] {
            var template = DayTemplate.defaults(for: .home)
            template.anchors = []
            template.endMinute = Int(end.timeIntervalSince(today) / 60)
            let plan = DayPlanner.plan(DayPlanner.Input(
                template: template, day: today, now: at(8), focusMinutes: 60, breakMinutes: 10))
            XCTAssertEqual(plan.blocks.count, 1)
            let focus = try XCTUnwrap(plan.blocks.first)
            XCTAssertEqual(focus.source, .focus)
            XCTAssertEqual(focus.start, at(8))
            XCTAssertEqual(focus.minutes, expected)
        }
    }

    /// A wrap-up saved by an older version — every template started with
    /// one — is read as what it meant: the day's end, with no session for it.
    func testASavedWrapUpIsLeftOut() throws {
        let json = #"""
        {"dayType":"home","startMinute":480,"endMinute":960,"sitStand":true,"anchors":[
          {"id":"lunch","name":"Lunch","typeId":"needs","timing":{"at":{"minute":720}},"minutes":45,"flexibility":30},
          {"id":"wrapup","name":"Wrap up","typeId":"focus","timing":{"atEnd":{}},"minutes":15,"flexibility":0}
        ]}
        """#
        let template = try JSONDecoder().decode(DayTemplate.self, from: Data(json.utf8))
        XCTAssertEqual(template.anchors.map(\.id), ["lunch"])
        XCTAssertEqual(template.endMinute, 960)
    }

    /// Nothing before the five minutes under way — which is in the plan, so
    /// the block that should be running now can be started now.
    func testNothingIsPlannedInThePast() {
        let plan = plan(now: at(13, 2))
        XCTAssertTrue(plan.blocks.allSatisfy { $0.start >= at(13) })
        XCTAssertEqual(plan.blocks.first?.start, at(13))
        // Workout and lunch had their chance; the day still has room for them.
        XCTAssertNotNil(block("anchor-workout", in: plan))
    }

    func testTheRunningSessionHoldsItsTime() {
        let plan = plan(now: at(9), busyUntil: at(9, 40))
        XCTAssertEqual(plan.blocks.first?.start, at(9, 40))
    }

    // MARK: - Working around the calendar

    /// The case the old auto mode got wrong: a meeting booked over the
    /// workout. It stays inside its window, clear of the meeting, and lunch
    /// still follows it.
    func testAMeetingOverTheWorkoutMovesItWithinItsWindow() throws {
        let plan = plan(events: [event("Design review", at(10, 45), at(11, 30))])
        assertNoOverlaps(plan)
        let workout = try XCTUnwrap(block("anchor-workout", in: plan))
        XCTAssertGreaterThanOrEqual(workout.start, at(10, 30))
        XCTAssertLessThanOrEqual(workout.start, at(11, 30))
        XCTAssertTrue(workout.start >= at(11, 30) || workout.end <= at(10, 45))
        let lunch = try XCTUnwrap(block("anchor-lunch", in: plan))
        XCTAssertGreaterThanOrEqual(lunch.start, workout.end)
    }

    func testAnAnchorPushedOutOfItsWindowSaysSo() throws {
        let plan = plan(events: [event("Offsite", at(10), at(12, 30))])
        let workout = try XCTUnwrap(block("anchor-workout", in: plan))
        XCTAssertFalse((at(10)..<at(12, 30)).contains(workout.start))
        XCTAssertTrue(plan.notes.contains { $0.id == "workout" })
    }

    func testAnAnchorWithNoRoomAnywhereIsReportedNotDropped() {
        let plan = plan(events: [event("Conference", at(8), at(16, 30))])
        XCTAssertNil(block("anchor-workout", in: plan))
        XCTAssertTrue(plan.notes.contains { $0.id == "workout" && $0.text.contains("No room") })
    }

    func testAppointmentsGetTravelTimeEitherSide() {
        let plan = plan(events: [event("Dentist", at(14), at(15), .appointment, typeId: nil)])
        assertNoOverlaps(plan)
        let others = plan.blocks.filter { $0.source != .calendar }
        XCTAssertFalse(others.contains { $0.end > at(13, 45) && $0.start < at(15, 15) })
    }

    func testAWorkoutOnTheCalendarIsTheWorkoutAndLunchFollowsIt() throws {
        let gym = event("Gym", at(12), at(13), .workout, typeId: "move")
        let plan = plan(events: [gym], satisfied: ["move": at(13)])
        XCTAssertNil(block("anchor-workout", in: plan))
        XCTAssertEqual(try XCTUnwrap(block("anchor-lunch", in: plan)).start, at(13))
    }

    /// A workout done at 6am shouldn't put lunch at 7 — lunch goes where it
    /// would have followed the workout's ideal time.
    func testLunchAfterAnEarlyWorkoutStillLandsAtLunchtime() throws {
        let plan = plan(satisfied: ["move": at(7)])
        XCTAssertEqual(try XCTUnwrap(block("anchor-lunch", in: plan)).start, at(12))
    }

    // MARK: - Replanning

    /// A small change elsewhere doesn't make an anchor you've already seen
    /// jump about.
    func testReplanningKeepsAnchorsWhereTheyWere() throws {
        let first = plan(events: [event("Standup", at(10, 45), at(11, 15))])
        let workout = try XCTUnwrap(block("anchor-workout", in: first))
        let second = plan(now: at(9, 10), events: [event("Standup", at(10, 45), at(11, 15)),
                                                   event("1:1", at(9, 30), at(10))],
                          previous: first)
        XCTAssertEqual(block("anchor-workout", in: second)?.start, workout.start)
    }

    func testADifferentDayOnlyFollowsTheCalendar() {
        var template = DayTemplate.defaults(for: .home)
        template.anchors = []
        let plan = plan(events: [event("Standup", at(9), at(9, 15))], template: template, fillsGaps: false)
        XCTAssertEqual(plan.blocks.map(\.source), [.calendar])
    }

    // MARK: - Guessing the kind of day

    func testTheCalendarSaysWhatKindOfDayItIs() {
        let guess = DayTypeInference.guess(allDayTitles: ["In office"], meetings: 0, meetingsWithRoom: 0,
                                           history: [], today: at(8))
        XCTAssertEqual(guess.dayType, .office)
        XCTAssertNotNil(guess.reason)
    }

    /// A weekday planned as one kind of day is that kind — unless the
    /// calendar says otherwise for this one.
    func testTheDaysYouChoseDecideShortOfTheCalendar() {
        let office = DayTypeInference.guess(allDayTitles: [], meetings: 0, meetingsWithRoom: 0,
                                            history: [], planned: [.office], today: at(8))
        XCTAssertEqual(office.dayType, .office)
        XCTAssertNotNil(office.reason)

        let wfh = DayTypeInference.guess(allDayTitles: ["WFH"], meetings: 0, meetingsWithRoom: 0,
                                         history: [], planned: [.office], today: at(8))
        XCTAssertEqual(wfh.dayType, .home)
    }

    /// A template saved before the days could be chosen runs Monday to Friday.
    func testAnOlderTemplateIsPlannedOnWeekdays() throws {
        let json = #"{"dayType":"home","endMinute":990,"anchors":[],"sitStand":true}"#
        let template = try JSONDecoder().decode(DayTemplate.self, from: Data(json.utf8))
        XCTAssertEqual(template.weekdays, DayTemplate.workingWeek)
    }

    func testOutOfOfficeIsNotTheOffice() {
        let guess = DayTypeInference.guess(allDayTitles: ["Out of office"], meetings: 0, meetingsWithRoom: 0,
                                           history: [], today: at(8))
        XCTAssertEqual(guess.dayType, .home)
    }

    func testTheSameWeekdayLatelyDecides() {
        let history = [7, 14, 21].map { weeksAgo in
            DayTypeInference.PastDay(date: calendar.date(byAdding: .day, value: -weeksAgo, to: today)!,
                                     dayType: .office)
        }
        let guess = DayTypeInference.guess(allDayTitles: [], meetings: 0, meetingsWithRoom: 0,
                                           history: history, today: at(8))
        XCTAssertEqual(guess.dayType, .office)
    }

    func testBookedRoomsNudgeTowardTheOffice() {
        XCTAssertEqual(DayTypeInference.guess(allDayTitles: [], meetings: 3, meetingsWithRoom: 2,
                                              history: [], today: at(8)).dayType, .office)
        XCTAssertEqual(DayTypeInference.guess(allDayTitles: [], meetings: 6, meetingsWithRoom: 1,
                                              history: [], today: at(8)).dayType, .home)
    }
}

extension DayPlannerTests {
    /// Starting late moves things without anything being in the way — no
    /// note for that, only for a real clash.
    func testAPassedIdealTimeIsNotReportedAsAClash() {
        let plan = plan(now: at(16, 17))
        XCTAssertTrue(plan.notes.isEmpty, "\(plan.notes)")
    }
}

extension DayPlannerTests {
    func testAMeetingAddedOverTheWorkoutIsAnnouncedWithTheReason() throws {
        let before = plan()
        let after = plan(now: at(8, 30), events: [event("Design review", at(10, 45), at(11, 30))], previous: before)
        let change = try XCTUnwrap(DayPlanner.change(from: before, to: after, now: at(8, 30)))
        XCTAssertEqual(change.anchorId, "workout")
        XCTAssertEqual(change.from, at(11))
        XCTAssertEqual(change.reason, "because “Design review” was added")
    }

    /// Starting lunch early takes Lunch off the plan because it's happening,
    /// not because there's no room for it.
    func testStartingAnAnchorIsNotAnnouncedAsDroppingIt() throws {
        let before = plan()
        XCTAssertEqual(try XCTUnwrap(block("anchor-lunch", in: before)).start, at(12))
        let after = plan(now: at(11, 50), satisfied: ["eat": at(12, 50)], busyUntil: at(12, 50),
                         previous: before)
        XCTAssertNil(block("anchor-lunch", in: after))
        XCTAssertNil(DayPlanner.change(from: before, to: after, now: at(11, 50), busyUntil: at(12, 50),
                                       satisfied: ["eat": at(12, 50)]))
        // Without it having started, the same gap is news.
        XCTAssertNotNil(DayPlanner.change(from: before, to: after, now: at(11, 50), busyUntil: at(12, 50)))
    }

    func testNothingToAnnounceWhenNothingMoved() {
        let before = plan()
        XCTAssertNil(DayPlanner.change(from: before, to: plan(now: at(8, 30), previous: before), now: at(8, 30)))
    }

    /// Undo keeps the workout where it was, meeting or not — that was the choice.
    func testAPinnedAnchorStaysPutEvenOverAMeeting() throws {
        var input = DayPlanner.Input(template: .defaults(for: .home), day: today, now: at(8),
                                     events: [event("Design review", at(10, 45), at(11, 30))])
        input.pins = ["workout": at(11)]
        let plan = DayPlanner.plan(input)
        XCTAssertEqual(try XCTUnwrap(block("anchor-workout", in: plan)).start, at(11))
    }
}

extension EventClassifierTests {
    func testATaughtKindBeatsTheGuessButNotADecline() {
        var facts = CalendarEventFacts(title: "Standup")
        facts.otherPeople = 5
        facts.taughtKind = .focusHold
        XCTAssertEqual(EventClassifier.classify(facts), .focusHold)
        facts.myResponse = .declined
        XCTAssertEqual(EventClassifier.classify(facts), .ignored)
    }

    func testRulesAreFiledWithoutNumbers() {
        XCTAssertEqual(EventClassifier.ruleKey(for: "Sprint 42 review"), EventClassifier.ruleKey(for: "Sprint 43 Review"))
        XCTAssertEqual(EventClassifier.ruleKey(for: "Dentist"), "dentist")
    }
}

extension DayPlannerTests {
    /// Straight on from focus, the next thing is the break — the rule that
    /// keeps the autopilot from running focus into focus all day.
    func testFocusCarriesOnIntoABreakNotMoreFocus() {
        var input = DayPlanner.Input(template: .defaults(for: .home), day: today, now: at(9, 30))
        input.template.anchors = []
        input.busyUntil = at(9, 50)
        input.precedingFocusUntil = at(9, 50)
        let plan = DayPlanner.plan(input)
        XCTAssertEqual(plan.blocks.first?.source, .rest)
        XCTAssertEqual(plan.blocks.first?.start, at(9, 50))
    }
}

extension DayPlannerTests {
    /// The plan's blocks sit among the day's entries in time order.
    func testPlannedBlocksSitAmongTheDaysEntries() {
        let done = SessionEntry(id: UUID(), category: "focus", durationSeconds: 3000,
                                startDate: at(8), endDate: at(8, 50))
        let later = PlannedBlock(id: "focus-600", start: at(10), end: at(10, 50), typeId: "focus",
                                 title: "Focus", source: .focus)
        let sooner = PlannedBlock(id: "rest-590", start: at(9, 50), end: at(10), typeId: "break",
                                  title: "Break", source: .rest)
        let items = DaySummary.dayItems(entries: [done], wake: at(7), bed: nil, planned: [later, sooner])
        XCTAssertEqual(items.map(\.id), ["wakeup", done.id.uuidString, "planned-rest-590", "planned-focus-600"])
    }

    /// The running session has no entry until it ends, so it joins the list
    /// on its own, where it started.
    func testTheRunningSessionSitsWhereItStarted() {
        let done = SessionEntry(id: UUID(), category: "focus", durationSeconds: 3000,
                                startDate: at(8), endDate: at(8, 50))
        let next = PlannedBlock(id: "focus-600", start: at(10), end: at(10, 50), typeId: "focus",
                                title: "Focus", source: .focus)
        let running = Session(typeId: "break", mode: .break, totalDuration: 300,
                              startDate: at(9), targetEndDate: at(9, 5))
        let items = DaySummary.dayItems(entries: [done], wake: nil, planned: [next], active: running)
        XCTAssertEqual(items.map(\.id), [done.id.uuidString, "active", "planned-focus-600"])
    }

    // MARK: - A meeting ended early

    private func entry(_ typeId: String, _ start: Date, _ end: Date) -> SessionEntry {
        SessionEntry(id: UUID(), category: typeId, durationSeconds: end.timeIntervalSince(start),
                     startDate: start, endDate: end)
    }

    /// Stand Up booked 10:00–10:30, its meeting ended at 10:20: the event is
    /// over at 10:20, and the plan has something to do from then.
    func testAMeetingEndedEarlyGivesItsTimeBack() {
        let standUp = event("Stand Up", at(10), at(10, 30))
        let log = [entry("meeting", at(10, 3), at(10, 20))]

        let events = DayPlanner.attended([standUp], log: log, runningTypeId: nil)

        XCTAssertEqual(events.first?.end, at(10, 20))
        let replanned = plan(now: at(10, 21), events: events)
        let next = replanned.blocks.filter { $0.end > at(10, 21) }.min { $0.start < $1.start }
        XCTAssertNotNil(next)
        XCTAssertLessThan(next!.start, at(10, 30), "something is planned before the booked end")
        XCTAssertNotEqual(next?.title, "Stand Up")
    }

    /// While the meeting is still running, the event stands as booked.
    func testAMeetingStillRunningKeepsItsSlot() {
        let standUp = event("Stand Up", at(10), at(10, 30))
        let log = [entry("meeting", at(9), at(9, 30))]

        let events = DayPlanner.attended([standUp], log: log, runningTypeId: "meeting")

        XCTAssertEqual(events.first?.end, at(10, 30))
    }

    /// A meeting of the same type that ended before this one began was for
    /// something else, and says nothing about this event.
    func testAnEarlierMeetingDoesNotEndThisOne() {
        let standUp = event("Stand Up", at(10), at(10, 30))
        let log = [entry("meeting", at(9), at(9, 30))]

        let events = DayPlanner.attended([standUp], log: log, runningTypeId: nil)

        XCTAssertEqual(events.first?.end, at(10, 30))
    }
}

import XCTest
@testable import Cadence

final class AutopilotTests: XCTestCase {

    private let calendar = Calendar.current
    private var today: Date { calendar.startOfDay(for: Date()) }
    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: today)!
    }

    private func block(_ id: String, _ start: Date, _ end: Date, typeId: String?,
                       source: PlannedBlock.Source = .focus,
                       kind: CalendarEventKind? = nil) -> PlannedBlock {
        PlannedBlock(id: id, start: start, end: end, typeId: typeId, title: id, source: source, eventKind: kind)
    }

    private var plan: DayPlan {
        DayPlan(blocks: [
            block("focus-540", at(9), at(9, 50), typeId: "focus"),
            block("rest-590", at(9, 50), at(10), typeId: "break", source: .rest),
            block("event-standup", at(10), at(10, 30), typeId: "meeting", source: .calendar, kind: .meeting),
            block("event-dentist", at(14), at(15), typeId: nil, source: .calendar, kind: .appointment),
        ], notes: [])
    }

    private func decide(now: Date, running: String? = nil, until: Date? = nil,
                        present: Bool = true) -> Autopilot.Action {
        Autopilot.decide(.init(now: now, plan: plan, sessionTypeId: running, sessionEnd: until,
                               userPresent: present, dayEnd: at(16, 30)))
    }

    func testStartsTheBlockUnderWayWhenYoureThere() {
        XCTAssertEqual(decide(now: at(9, 5)), .start(plan.blocks[0]))
        XCTAssertEqual(decide(now: at(9, 5), present: false), .none)
    }

    func testMovesFromFocusToTheBreakWhenFocusIsDone() {
        XCTAssertEqual(decide(now: at(9, 50), running: "focus", until: at(9, 50)), .switchTo(plan.blocks[1]))
    }

    func testAMeetingStartingTakesOverMidSession() {
        XCTAssertEqual(decide(now: at(10), running: "focus", until: at(10, 20)), .switchTo(plan.blocks[2]))
    }

    /// A session you started yourself runs to its own end; the plan waits.
    func testLeavesASessionYouStartedAloneUntilItsEnd() {
        XCTAssertEqual(decide(now: at(9, 55), running: "media", until: at(10, 30)), .none)
    }

    func testEndsTheSessionInTimeToLeaveForAnAppointment() {
        XCTAssertEqual(decide(now: at(13, 50), running: "focus", until: at(14, 30)), .end)
        XCTAssertEqual(decide(now: at(13, 50)), .none)
    }

    // MARK: - In the app

    private func makeState(level: Autopilot.Level = .autoStart) -> AppState {
        UserDefaults.standard.removeObject(forKey: "cadence.activeSession")
        let preferences = PreferencesStore(persisted: false)
        preferences.hasCompletedOnboarding = true
        preferences.workdayWeekdaysOnly = false
        preferences.workdayStartMinute = 0
        preferences.workdayEndMinute = 24 * 60 - 5
        preferences.autopilotLevel = level
        let state = AppState(statsStore: StatsStore(persisted: false),
                             habitStore: HabitStore(persisted: false),
                             sleepStore: SleepStore(persisted: false),
                             sessionTypeStore: SessionTypeStore(persisted: false),
                             preferences: preferences,
                             dayContextStore: DayContextStore(persisted: false),
                             pilotLog: PilotLog(fileURL: nil),
                             dayTemplateStore: DayTemplateStore(persisted: false))
        // Started without the morning sheet's own first-block start, so the
        // autopilot is the one to start it.
        state.dayContextStore.markStarted(.home, isUnusual: false, at: Date(),
                                          for: DayRows.key(for: Date()))
        state.refreshPlan()
        return state
    }

    func testTheCountdownStartsTheBlockUnlessSkipped() throws {
        let state = makeState()
        // Focus and breaks only: an anchor due at this hour would be due, not
        // counted down.
        var template = state.template(for: .home)
        template.anchors = []
        state.updateTemplate(template)
        let first = try XCTUnwrap(state.todayPlan?.blocks.first { $0.typeId != nil })
        let now = first.start.addingTimeInterval(-10)
        state.pilotTick(now: now, secondsSinceInput: 3)
        let offer = try XCTUnwrap(state.pilotOffer)
        XCTAssertNil(state.activeSession)

        state.pilotTick(now: offer.fireAt, secondsSinceInput: 3)
        XCTAssertNil(state.pilotOffer)
        XCTAssertEqual(state.activeSession?.typeId, first.typeId)
    }

    func testSkippingLeavesTheBlockAlone() throws {
        let state = makeState()
        var template = state.template(for: .home)
        template.anchors = []
        state.updateTemplate(template)
        let first = try XCTUnwrap(state.todayPlan?.blocks.first { $0.typeId != nil })
        state.pilotTick(now: first.start.addingTimeInterval(-10), secondsSinceInput: 3)
        state.skipPilotOffer(snooze: false)
        state.pilotTick(now: first.start.addingTimeInterval(60), secondsSinceInput: 3)
        XCTAssertNil(state.pilotOffer)
        XCTAssertNil(state.activeSession)
    }

    func testSuggestNeverStartsAnything() throws {
        let state = makeState(level: .suggest)
        let first = try XCTUnwrap(state.todayPlan?.blocks.first { $0.typeId != nil })
        state.pilotTick(now: first.start.addingTimeInterval(-10), secondsSinceInput: 3)
        XCTAssertNil(state.pilotOffer)
        XCTAssertNotNil(state.todayPlan)
    }

    func testPausingHandsTheDayBack() throws {
        let state = makeState()
        var template = state.template(for: .home)
        template.anchors = []
        state.updateTemplate(template)
        let first = try XCTUnwrap(state.todayPlan?.blocks.first { $0.typeId != nil })
        state.pausePilot(until: first.start.addingTimeInterval(3600))
        state.pilotTick(now: first.start.addingTimeInterval(-10), secondsSinceInput: 3)
        XCTAssertNil(state.pilotOffer)
    }

    /// Walking away mid-focus ends the session at the last keystroke, and
    /// coming back asks what the time was.
    func testSteppingAwayEndsFocusAtYourLastKeystrokeAndAsksAboutIt() throws {
        let state = makeState(level: .suggest)
        state.selectedTypeId = "focus"
        state.selectPreset(50)
        state.startSession()
        let now = Date()
        state.pilotTick(now: now.addingTimeInterval(11 * 60), secondsSinceInput: 11 * 60)
        XCTAssertNil(state.activeSession)
        let ended = state.pilotLog.events().compactMap { event -> Int? in
            if case let .sessionEnded(_, _, elapsed, .away, _) = event.kind { return elapsed }
            return nil
        }
        XCTAssertEqual(try XCTUnwrap(ended.first), 0, accuracy: 2)

        state.pilotTick(now: now.addingTimeInterval(45 * 60), secondsSinceInput: 2)
        let away = try XCTUnwrap(state.awayReturn)
        XCTAssertEqual(away.typeIds.first, "move") // the workout hasn't happened yet
        state.answerAway(typeId: "needs")
        XCTAssertNil(state.awayReturn)
        XCTAssertTrue(state.statsStore.today.sessionLog.contains { $0.category == "needs" })
    }
}

extension AutopilotTests {
    func testABreakBlocksWorkSitesInsteadOfDistractions() {
        let state = makeState(level: .suggest)
        state.selectedTypeId = "break"
        state.selectPreset(5)
        state.startSession()
        XCTAssertTrue(state.websiteBlocker.isBreakActive)
        XCTAssertFalse(state.websiteBlocker.isSessionActive)

        state.selectedTypeId = "focus"
        state.selectPreset(25)
        state.startSession()
        XCTAssertFalse(state.websiteBlocker.isBreakActive)
    }

    /// A break doesn't start mid-sentence.
    func testABreakWaitsWhileYoureTyping() throws {
        let state = makeState()
        var template = state.template(for: .home)
        template.anchors = []
        state.updateTemplate(template)
        state.selectedTypeId = "focus"
        state.selectPreset(5)
        state.startSession()
        // Focus has run its planned length; the plan now owes a break.
        let now = try XCTUnwrap(state.activeSession?.targetEndDate).addingTimeInterval(1)
        state.refreshPlan(now: now)
        state.pilotTick(now: now, secondsSinceInput: 1)
        let offer = try XCTUnwrap(state.pilotOffer)
        XCTAssertEqual(offer.block.source, .rest)

        state.pilotTick(now: offer.fireAt, secondsSinceInput: 1)
        XCTAssertEqual(state.pilotOffer?.deferrals, 1)
        XCTAssertEqual(state.activeSession?.typeId, "focus")

        state.pilotTick(now: offer.fireAt.addingTimeInterval(30), secondsSinceInput: 20)
        XCTAssertEqual(state.activeSession?.typeId, "break")
    }

    func testTypingThroughABreakIsNoticedOnce() {
        let state = makeState(level: .suggest)
        state.selectedTypeId = "break"
        state.selectPreset(5)
        state.startSession()
        let start = Date()
        state.pilotTick(now: start.addingTimeInterval(5), secondsSinceInput: 1)
        XCTAssertFalse(state.breakInterrupted, "a grace for the click that started it")
        state.pilotTick(now: start.addingTimeInterval(40), secondsSinceInput: 1)
        state.pilotTick(now: start.addingTimeInterval(45), secondsSinceInput: 1)
        XCTAssertTrue(state.breakInterrupted)
        XCTAssertEqual(state.pilotLog.events().filter { $0.kind == .breakInterrupted }.count, 1)
    }
}

/// Workouts and lunch: due, never started under your hands.
extension AutopilotTests {
    /// A day whose only anchor is a workout due right now.
    private func stateWithWorkoutDue() -> AppState {
        let state = makeState()
        var template = state.template(for: .home)
        let slot = TimeFormatting.minutesFromMidnight(of: Date()) / 5 * 5
        template.anchors = [DayAnchor(id: "workout", name: "Workout", typeId: "move",
                                      timing: .at(minute: slot), minutes: 60, flexibility: .exact)]
        state.updateTemplate(template)
        return state
    }

    func testAWorkoutIsDueNotCountedDown() throws {
        let state = stateWithWorkoutDue()
        state.pilotTick(now: Date(), secondsSinceInput: 2)
        XCTAssertNil(state.pilotOffer)
        XCTAssertEqual(state.dueDeparture?.block.typeId, "move")
        XCTAssertEqual(state.interruption.map { if case .departure = $0 { true } else { false } }, true)
        XCTAssertNil(state.activeSession)

        // Still typing a minute later: still due, still nothing started.
        state.pilotTick(now: Date().addingTimeInterval(60), secondsSinceInput: 1)
        XCTAssertNotNil(state.dueDeparture)
        XCTAssertNil(state.activeSession)
    }

    /// Get up and it starts — from when you got up, and the focus you were
    /// in ends there.
    func testStepAwayAndItStartsFromWhenYouLeft() throws {
        let state = stateWithWorkoutDue()
        state.selectedTypeId = "focus"
        state.selectPreset(30)
        state.startSession()
        state.pilotTick(now: Date(), secondsSinceInput: 2)
        // The focus session is yours until its end; make it due by ending
        // focus's plan now.
        let now = Date().addingTimeInterval(31 * 60)
        state.refreshPlan(now: now)
        state.pilotTick(now: now, secondsSinceInput: 2)
        XCTAssertNotNil(state.dueDeparture)
        XCTAssertEqual(state.activeSession?.typeId, "focus")

        let later = now.addingTimeInterval(4 * 60)
        state.pilotTick(now: later, secondsSinceInput: 200)
        let move = try XCTUnwrap(state.activeSession)
        XCTAssertEqual(move.typeId, "move")
        XCTAssertEqual(move.startDate.timeIntervalSince1970, later.addingTimeInterval(-200).timeIntervalSince1970,
                       accuracy: 1)
        let focus = try XCTUnwrap(state.statsStore.today.sessionLog.last { $0.category == "focus" })
        XCTAssertEqual(focus.endDate.timeIntervalSince1970, move.startDate.timeIntervalSince1970, accuracy: 1)
    }

    func testSkippingAWorkoutTakesItOutOfToday() {
        let state = stateWithWorkoutDue()
        state.pilotTick(now: Date(), secondsSinceInput: 2)
        state.skipDeparture()
        XCTAssertNil(state.dueDeparture)
        XCTAssertFalse(state.todayPlan?.blocks.contains { $0.id == "anchor-workout" } ?? true)
    }

    /// One thing at a time: a block about to start comes before standing up.
    func testTheMostPressingInterruptionComesFirst() throws {
        let state = makeState()
        var template = state.template(for: .home)
        template.anchors = []
        state.updateTemplate(template)
        state.posturePrompt = .stand
        XCTAssertEqual(state.interruption, .posture(.stand))
        let first = try XCTUnwrap(state.todayPlan?.blocks.first { $0.typeId != nil && $0.source != .anchor })
        state.pilotTick(now: first.start.addingTimeInterval(-10), secondsSinceInput: 3)
        if case .offer = state.interruption {} else { XCTFail("expected the countdown first, got \(String(describing: state.interruption))") }
    }
}

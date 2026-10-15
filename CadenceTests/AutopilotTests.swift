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

    private func makeState(level: Autopilot.Level = .guide) -> AppState {
        UserDefaults.standard.removeObject(forKey: "cadence.activeSession")
        UserDefaults.standard.removeObject(forKey: AppState.postureKey)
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

    /// The prompt counts down to its time and then waits there: nothing
    /// starts until you press it.
    func testThePromptNeverStartsAnythingByItself() throws {
        let state = makeState()
        var template = state.template(for: .home)
        template.anchors = []
        state.updateTemplate(template)
        let first = try XCTUnwrap(state.todayPlan?.blocks.first { $0.typeId != nil })
        state.pilotTick(now: first.start.addingTimeInterval(-10), secondsSinceInput: 3)
        let offer = try XCTUnwrap(state.pilotOffer)

        for minutes in [0, 1, 5, 20] {
            state.pilotTick(now: offer.dueAt.addingTimeInterval(Double(minutes) * 60), secondsSinceInput: 3)
        }
        XCTAssertNil(state.activeSession)
        XCTAssertNotNil(state.pilotOffer, "still waiting for an answer")

        state.acceptPilotOffer()
        XCTAssertEqual(state.activeSession?.typeId, first.typeId)
        XCTAssertNil(state.pilotOffer)
    }

    /// Running over keeps it what it is: the prompt to switch waits, and the
    /// session stays its own type however long it goes.
    func testASessionThatRunsOverStaysWhatItIs() throws {
        let state = makeState()
        var template = state.template(for: .home)
        template.anchors = []
        state.updateTemplate(template)
        state.selectedTypeId = "focus"
        state.selectPreset(5)
        state.startSession()
        let end = try XCTUnwrap(state.activeSession?.targetEndDate)
        // A heads-up just before its time is up...
        state.pilotTick(now: end.addingTimeInterval(-20), secondsSinceInput: 2)
        XCTAssertNotNil(state.pilotOffer)
        // ...and long after, still focus.
        for minutes in [1, 10, 30] {
            let now = end.addingTimeInterval(Double(minutes) * 60)
            state.refreshPlan(now: now)
            state.pilotTick(now: now, secondsSinceInput: 2)
        }
        XCTAssertEqual(state.activeSession?.typeId, "focus")
        let text = try state.promptText(for: XCTUnwrap(state.pilotOffer), at: end.addingTimeInterval(600))
        XCTAssertEqual(text.title, "Time for a break")
        XCTAssertEqual(text.action, "Switch now")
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
        state.answerAway(typeId: "eat")
        XCTAssertNil(state.awayReturn)
        XCTAssertTrue(state.statsStore.today.sessionLog.contains { $0.category == "eat" })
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

    func testAWorkoutIsDueAndWaitsForYou() throws {
        let state = stateWithWorkoutDue()
        state.pilotTick(now: Date(), secondsSinceInput: 2)
        let offer = try XCTUnwrap(state.pilotOffer)
        XCTAssertEqual(offer.block.typeId, "move")
        XCTAssertEqual(state.promptText(for: offer, at: Date().addingTimeInterval(60)).title, "Workout is due")
        // Typing on, or stepping away: either way it starts only when asked.
        state.pilotTick(now: Date().addingTimeInterval(60), secondsSinceInput: 1)
        state.pilotTick(now: Date().addingTimeInterval(300), secondsSinceInput: 240)
        XCTAssertNil(state.activeSession)
        state.acceptPilotOffer()
        XCTAssertEqual(state.activeSession?.typeId, "move")
    }

    func testSkippingAWorkoutTriesItAgainLater() {
        let state = stateWithWorkoutDue()
        let now = Date()
        state.pilotTick(now: now, secondsSinceInput: 2)
        XCTAssertTrue(state.offersNotToday(for: state.pilotOffer!))
        state.skipPilotOffer(snooze: false, now: now)
        XCTAssertNil(state.pilotOffer)
        // Still wanted today, just not now: an hour on at the soonest, or
        // nowhere if the day has no room left after that.
        if let workout = state.todayPlan?.blocks.first(where: { $0.id == "anchor-workout" }) {
            XCTAssertGreaterThanOrEqual(workout.start, now.addingTimeInterval(AppState.anchorSkipDelay - 1))
        }
        XCTAssertTrue(state.todayContext.droppedAnchors.isEmpty)
    }

    func testNotTodayTakesAWorkoutOutOfTodayForGood() {
        let state = stateWithWorkoutDue()
        state.pilotTick(now: Date(), secondsSinceInput: 2)
        state.dropPilotOffer()
        XCTAssertNil(state.pilotOffer)
        XCTAssertFalse(state.todayPlan?.blocks.contains { $0.id == "anchor-workout" } ?? true)
        XCTAssertEqual(state.todayContext.droppedAnchors, ["workout"])
        // Kept with the day, so a relaunch doesn't bring it back.
        let relaunched = AppState(statsStore: StatsStore(persisted: false),
                                  habitStore: HabitStore(persisted: false),
                                  sleepStore: SleepStore(persisted: false),
                                  sessionTypeStore: SessionTypeStore(persisted: false),
                                  preferences: state.preferences,
                                  dayContextStore: state.dayContextStore,
                                  pilotLog: PilotLog(fileURL: nil),
                                  dayTemplateStore: state.dayTemplateStore)
        relaunched.refreshPlan()
        XCTAssertFalse(relaunched.todayPlan?.blocks.contains { $0.id == "anchor-workout" } ?? true)
        // Only today: the app left open overnight plans tomorrow with it.
        let tomorrow = Date().addingTimeInterval(24 * 60 * 60)
        XCTAssertTrue(state.previewPlan(for: .home, now: tomorrow).blocks.contains { $0.id == "anchor-workout" })
    }

    func testNotTodayFromTheNotificationTakesTheWorkoutOut() {
        let state = stateWithWorkoutDue()
        state.handleReminderAction(.plan, .none, ["anchorId": "workout", "typeId": "move", "notToday": true])
        XCTAssertEqual(state.todayContext.droppedAnchors, ["workout"])
        XCTAssertFalse(state.todayPlan?.blocks.contains { $0.id == "anchor-workout" } ?? true)
    }

    func testOnlyAnchorsOfferNotToday() throws {
        let state = makeState()
        var template = state.template(for: .home)
        template.anchors = []
        state.updateTemplate(template)
        let first = try XCTUnwrap(state.todayPlan?.blocks.first { $0.typeId != nil })
        state.pilotTick(now: first.start.addingTimeInterval(-10), secondsSinceInput: 3)
        XCTAssertFalse(state.offersNotToday(for: try XCTUnwrap(state.pilotOffer)))
    }

    func testADayRecordFromBeforeNotTodayStillReads() throws {
        let old = #"{"dateKey":"2026-10-15","isUnusual":false,"skippedMorning":false}"#
        let context = try JSONDecoder().decode(DayContext.self, from: Data(old.utf8))
        XCTAssertEqual(context.droppedAnchors, [])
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

extension AutopilotTests {
    /// An appointment coming up is a prompt to leave — the session isn't
    /// ended for you.
    func testAnAppointmentPromptsYouToLeaveWithoutEndingAnything() throws {
        let state = makeState()
        var template = state.template(for: .home)
        template.anchors = []
        state.updateTemplate(template)
        state.selectedTypeId = "focus"
        state.selectPreset(50)
        state.startSession()
        // The decision itself is covered by the pure tests; here, that acting
        // on it is left to you.
        let plan = try XCTUnwrap(state.todayPlan)
        let now = Date()
        let dentist = PlannedBlock(id: "event-dentist", start: now.addingTimeInterval(10 * 60),
                                   end: now.addingTimeInterval(70 * 60), typeId: nil, title: "Dentist",
                                   source: .calendar, eventKind: .appointment)
        XCTAssertEqual(Autopilot.decide(.init(now: now, plan: DayPlan(blocks: plan.blocks + [dentist], notes: []),
                                              sessionTypeId: "focus", sessionEnd: now.addingTimeInterval(3000),
                                              userPresent: true, dayEnd: now.addingTimeInterval(8 * 3600))),
                       .end)
        XCTAssertEqual(state.activeSession?.typeId, "focus")
    }

    /// A build that started sessions by itself left one of those levels
    /// stored; it reads as prompting now.
    func testAnOldSelfStartingLevelReadsAsPrompting() throws {
        XCTAssertNil(Autopilot.Level(rawValue: "autoStart"))
        XCTAssertEqual(PreferencesStore.Default.autopilotLevel, .guide)
    }
}

extension AutopilotTests {
    /// Time away can be filed as any type, not only the likely ones.
    func testTimeAwayCanBeAnyType() throws {
        let state = makeState(level: .suggest)
        let now = Date()
        state.pilotTick(now: now, secondsSinceInput: 11 * 60)
        state.pilotTick(now: now.addingTimeInterval(30 * 60), secondsSinceInput: 2)
        let away = try XCTUnwrap(state.awayReturn)
        let others = state.awayOtherTypes(away).map(\.id)
        let other = try XCTUnwrap(others.first)
        XCTAssertTrue(Set(others).isDisjoint(with: away.typeIds))
        XCTAssertEqual(Set(others + away.typeIds), Set(state.sessionTypeStore.orderedTypes.map(\.id)))

        state.answerAway(typeId: other)
        XCTAssertTrue(state.statsStore.today.sessionLog.contains { $0.category == other })
    }
}

extension AutopilotTests {
    /// The music button plays and pauses Music itself; whether a break
    /// starts music is Settings' to say, and the button leaves it alone.
    func testTheMusicButtonLeavesTheSettingAlone() {
        let state = makeState(level: .suggest)
        state.selectedTypeId = "break"
        state.selectPreset(5)
        state.startSession()
        XCTAssertTrue(state.isOnNothingBreak)
        state.toggleMusic()
        state.toggleMusic()
        XCTAssertEqual(state.preferences.breakSound, .breathing)
        // Nothing plays under tests, so there's nothing to switch from.
        XCTAssertFalse(state.offersBreakPlaylist)
    }
}

extension AutopilotTests {
    /// Ending early puts what's next to you straight away — after the
    /// write-up, when the type asks for one — rather than going quiet.
    func testEndingEarlyPromptsWhatsNext() throws {
        let state = makeState()
        var template = state.template(for: .home)
        template.anchors = []
        state.updateTemplate(template)
        state.selectedTypeId = "focus"
        state.selectPreset(50)
        state.startSession(startingAt: Date().addingTimeInterval(-10 * 60))
        state.endSession()
        XCTAssertNotNil(state.pendingReflection)
        XCTAssertNil(state.pilotOffer, "not over the write-up")

        state.dismissReflection()
        let offer = try XCTUnwrap(state.pilotOffer)
        XCTAssertEqual(offer.block.source, .rest, "after focus, a break")
        XCTAssertEqual(state.promptText(for: offer, at: Date().addingTimeInterval(60)).title, "Time for a break")
    }

    /// One or the other: the bar's recommendation stays quiet while the plan
    /// is prompting, and speaks when it isn't.
    func testSuggestionsGiveWayToPrompts() {
        XCTAssertFalse(makeState(level: .guide).showsSuggestions)
        XCTAssertTrue(makeState(level: .suggest).showsSuggestions)
    }
}

/// Ending the day early: what was running is logged and stopped, the rest of
/// the plan goes, and nothing asks again until tomorrow — unless you resume.
extension AutopilotTests {
    /// This suite's workday runs to 23:55, which leaves no room after it
    /// before tomorrow; a 17:00 end does.
    private func endingAtFive(_ state: AppState) -> Date {
        var template = state.template(for: .home)
        template.endMinute = 17 * 60
        state.updateTemplate(template)
        return TimeOfDay.date(fromMinuteOfDay: template.endMinute, on: Date())
    }

    private func dayEnded(_ state: AppState) -> Bool {
        state.pilotLog.events().contains { if case .dayEnded = $0.kind { true } else { false } }
    }

    func testEndingTheDayStopsTheSessionAndThePlan() {
        let state = makeState()
        state.selectedTypeId = "focus"
        state.selectPreset(30)
        state.startSession()

        state.endDay()
        XCTAssertNil(state.activeSession)
        XCTAssertNil(state.todayPlan)
        XCTAssertTrue(state.isDayEnded)
        XCTAssertEqual(state.activePanel, .wrapUp)
        XCTAssertTrue(dayEnded(state))
        XCTAssertFalse(state.isMorningDue())

        state.activePanel = nil
        state.pilotTick(secondsSinceInput: 1)
        XCTAssertNil(state.pilotOffer, "quiet until tomorrow")
    }

    func testResumingPicksThePlanBackUp() {
        let state = makeState()
        state.endDay()
        state.resumeDay()
        XCTAssertFalse(state.isDayEnded)
        XCTAssertNotNil(state.todayPlan)
        XCTAssertNil(state.activePanel)
        XCTAssertTrue(state.pilotLog.events().contains { $0.kind == .dayResumed })
    }

    /// Past the planned end the prompt says so, stays up while it's
    /// unanswered, and answering it ends the day.
    func testTheDayEndPromptEndsTheDay() throws {
        let state = makeState()
        let dayEnd = endingAtFive(state)
        state.pilotTick(now: dayEnd.addingTimeInterval(60), secondsSinceInput: 1)
        let offer = try XCTUnwrap(state.pilotOffer)
        let text = state.promptText(for: offer, at: dayEnd.addingTimeInterval(60))
        XCTAssertEqual(text.title, "Your day is done")
        XCTAssertEqual(text.action, "End my day")
        XCTAssertEqual(state.skipLabel(for: offer), "Keep going")

        for minutes in [2, 5, 30] {
            state.pilotTick(now: dayEnd.addingTimeInterval(Double(minutes) * 60), secondsSinceInput: 1)
        }
        XCTAssertEqual(state.pilotOffer, offer)

        state.acceptPilotOffer()
        XCTAssertTrue(state.isDayEnded)
        XCTAssertEqual(state.activePanel, .wrapUp)
    }

    func testKeepGoingIsNotAskedAgainToday() throws {
        let state = makeState()
        let dayEnd = endingAtFive(state)
        state.pilotTick(now: dayEnd.addingTimeInterval(60), secondsSinceInput: 1)
        XCTAssertNotNil(state.pilotOffer)
        state.skipPilotOffer(snooze: false)
        XCTAssertFalse(state.isDayEnded)
        state.pilotTick(now: dayEnd.addingTimeInterval(3600), secondsSinceInput: 1)
        XCTAssertNil(state.pilotOffer)
    }

    func testTheDayNoteIsFiledAndAnEmptyOneIsNot() {
        let state = makeState()
        let before = state.statsStore.today.sessionLog.count
        state.saveDayNote("  \n")
        XCTAssertEqual(state.statsStore.today.sessionLog.count, before)
        state.saveDayNote("Wrapped up early, good day.")
        XCTAssertEqual(state.statsStore.today.sessionLog.last?.reflection?.notes, "Wrapped up early, good day.")
    }
}

extension AutopilotTests {
    /// A break plays its loop from the start and stops it at the end; Music
    /// coming on takes over from it.
    func testTheBreathingLoopRunsForTheBreak() {
        let state = makeState(level: .suggest)
        state.selectedTypeId = "break"
        state.selectPreset(5)
        state.startSession()
        XCTAssertTrue(state.breathingLoop.isPlaying)

        state.startBreakPlaylist()
        XCTAssertFalse(state.breathingLoop.isPlaying)
        state.toggleBreathingLoop()
        XCTAssertTrue(state.breathingLoop.isPlaying)

        state.endBreakEarly()
        XCTAssertFalse(state.breathingLoop.isPlaying)
    }

    /// A quiet break stays quiet until asked, and -5m that would leave less
    /// than a minute ends it like its own button does — no write-up.
    func testAQuietBreakOffersTheLoopAndEndsCleanly() {
        let state = makeState(level: .suggest)
        state.preferences.breakSound = .silence
        state.selectedTypeId = "break"
        state.selectPreset(5)
        state.startSession()
        XCTAssertFalse(state.breathingLoop.isPlaying)
        state.toggleBreathingLoop()
        XCTAssertTrue(state.breathingLoop.isPlaying)

        state.subtractFiveMinutes()
        XCTAssertNil(state.activeSession)
        XCTAssertNil(state.pendingReflection)
        XCTAssertFalse(state.breathingLoop.isPlaying)
    }
}

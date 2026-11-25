import XCTest
@testable import Cadence

/// The groundwork for learning: what each day was, the log of what Cadence
/// offered and what was done about it, and noticing the morning.
final class PilotTests: XCTestCase {

    // MARK: - Day context

    func testADayWithNothingSaidReadsAsAUsualHomeDay() {
        let store = DayContextStore(persisted: false)
        let context = store.context(for: "2026-09-29")
        XCTAssertEqual(context.resolvedDayType, .home)
        XCTAssertFalse(context.isUnusual)
        XCTAssertTrue(context.isEmpty)
    }

    func testMarkingAndUnmarkingADay() {
        let store = DayContextStore(persisted: false)
        store.setDayType(.office, for: "2026-09-29")
        store.setUnusual(true, for: "2026-09-29")
        XCTAssertEqual(store.context(for: "2026-09-29"),
                       DayContext(dateKey: "2026-09-29", dayType: .office, isUnusual: true))

        store.setDayType(nil, for: "2026-09-29")
        store.setUnusual(false, for: "2026-09-29")
        XCTAssertNil(store.contexts["2026-09-29"])
    }

    /// Clearing a day is a tombstone, so a device that still has the old
    /// answer can't bring it back by syncing.
    func testClearingADaySurvivesMergingAnOlderCopy() throws {
        let phone = DayContextStore(persisted: false)
        phone.setUnusual(true, for: "2026-09-29")
        let stale = try XCTUnwrap(phone.syncPayload())

        let mac = DayContextStore(persisted: false)
        mac.merge(remoteData: stale)
        XCTAssertTrue(mac.context(for: "2026-09-29").isUnusual)

        mac.setUnusual(false, for: "2026-09-29")
        mac.merge(remoteData: stale)
        XCTAssertFalse(mac.context(for: "2026-09-29").isUnusual)
    }

    func testADayTypeFromALaterBuildReadsAsNotSaid() throws {
        let json = #"{"dateKey":"2026-09-29","dayType":"conference","isUnusual":true}"#
        let context = try JSONDecoder().decode(DayContext.self, from: Data(json.utf8))
        XCTAssertNil(context.dayType)
        XCTAssertTrue(context.isUnusual)
    }

    // MARK: - Day start

    private func at(_ hour: Int, _ minute: Int, dayOffset: Int = 0) -> Date {
        let day = Calendar.current.date(byAdding: .day, value: dayOffset,
                                        to: Calendar.current.startOfDay(for: Date()))!
        return Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }

    func testTheMorningStartsAtTheFirstSustainedInputAfterARest() {
        var detector = DayStartDetector()
        // Evening work — which, seen fresh from launch, starts yesterday
        // without being able to vouch for it — then the night, asleep.
        XCTAssertNil(detector.reading(at: at(22, 0, dayOffset: -1), secondsSinceInput: 5))
        XCTAssertEqual(detector.reading(at: at(22, 1, dayOffset: -1), secondsSinceInput: 5)?.restObserved,
                       false)
        // A mouse bumped at 6:30 isn't the day starting.
        XCTAssertNil(detector.reading(at: at(6, 30), secondsSinceInput: 10))
        XCTAssertNil(detector.reading(at: at(6, 31), secondsSinceInput: 70))
        // Sitting down at 8:00, still there at 8:01.
        XCTAssertNil(detector.reading(at: at(8, 0), secondsSinceInput: 20))
        XCTAssertEqual(detector.reading(at: at(8, 1), secondsSinceInput: 3),
                       .init(at: at(7, 59, dayOffset: 0).addingTimeInterval(40), restObserved: true))
        // And only once.
        XCTAssertNil(detector.reading(at: at(8, 2), secondsSinceInput: 3))
    }

    func testWorkingPastMidnightDoesNotStartTheNextDay() {
        var detector = DayStartDetector()
        _ = detector.reading(at: at(23, 58, dayOffset: -1), secondsSinceInput: 5)
        _ = detector.reading(at: at(23, 59, dayOffset: -1), secondsSinceInput: 5)
        XCTAssertNil(detector.reading(at: at(0, 10), secondsSinceInput: 5))
        XCTAssertNil(detector.reading(at: at(0, 11), secondsSinceInput: 5))
    }

    func testLaunchingMidDayStartsTheDayButCantVouchForTheRest() {
        var detector = DayStartDetector()
        XCTAssertNil(detector.reading(at: at(10, 0), secondsSinceInput: 5))
        XCTAssertEqual(detector.reading(at: at(10, 1), secondsSinceInput: 5)?.restObserved, false)
    }

    func testARelaunchOnADayAlreadyStartedStaysQuiet() {
        var detector = DayStartDetector(startedDayKey: DayRows.key(for: at(9, 0)))
        _ = detector.reading(at: at(9, 0), secondsSinceInput: 5)
        XCTAssertNil(detector.reading(at: at(9, 1), secondsSinceInput: 5))
    }
}

/// The morning sheet: when it comes up, and what answering it does.
final class MorningTests: XCTestCase {
    private func makeState() -> AppState {
        UserDefaults.standard.removeObject(forKey: "cadence.activeSession")
        let preferences = PreferencesStore(persisted: false)
        preferences.hasCompletedOnboarding = true
        preferences.workdayWeekdaysOnly = false
        preferences.workdayStartMinute = 0
        preferences.workdayEndMinute = 24 * 60 - 5
        let state = AppState(statsStore: StatsStore(persisted: false),
                             habitStore: HabitStore(persisted: false),
                             sleepStore: SleepStore(persisted: false),
                             sessionTypeStore: SessionTypeStore(persisted: false),
                             preferences: preferences,
                             dayContextStore: DayContextStore(persisted: false),
                             dayTemplateStore: DayTemplateStore(persisted: false))
        // Every day planned, so these hold on a weekend too.
        for type in DayType.allCases {
            var template = state.template(for: type)
            template.weekdays = Set(1...7)
            state.updateTemplate(template)
        }
        return state
    }

    private var morning: Date {
        Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
    }

    func testTheMorningSheetIsTheFirstThingOnAnUnstartedDay() {
        let state = makeState()
        XCTAssertTrue(state.isMorningDue(at: morning))
        state.presentMorningIfDue(now: morning)
        XCTAssertEqual(state.activePanel, .morning)
    }

    /// A device the day isn't started on doesn't put the Day Planner up in
    /// the morning, but can still start the day when asked.
    func testOnlyTheStartingDeviceOpensTheMorningSheet() {
        let state = makeState()
        state.preferences.startsDayHere = false
        XCTAssertFalse(state.isMorningDue(at: morning))
        state.presentMorningIfDue(now: morning)
        XCTAssertNil(state.activePanel)
        state.startDay(as: .home, now: morning)
        XCTAssertNotNil(state.todayContext.startedAt)
    }

    func testStartingTheDayMakesThePlanAndStartsItsFirstBlock() throws {
        let state = makeState()
        state.startDay(as: .home, now: Date())
        XCTAssertNil(state.activePanel)
        XCTAssertEqual(state.todayContext.dayType, .home)
        XCTAssertNotNil(state.todayContext.startedAt)
        XCTAssertNotNil(state.todayPlan)
        XCTAssertFalse(state.isMorningDue(at: morning))
    }

    /// A weekday you've left out of both kinds of day gets no morning.
    func testADayLeftOutOfBothGetsNoMorning() {
        let state = makeState()
        let today = Calendar.current.component(.weekday, from: morning)
        for type in DayType.allCases {
            var template = state.template(for: type)
            template.weekdays.remove(today)
            state.updateTemplate(template)
        }
        XCTAssertTrue(state.plannedDayTypes(on: morning).isEmpty)
        XCTAssertFalse(state.isMorningDue(at: morning))
    }

    /// A weekday given to one kind of day is that kind, without guessing.
    func testADayGivenToOneKindIsThatKind() {
        let state = makeState()
        let today = Calendar.current.component(.weekday, from: morning)
        var home = state.template(for: .home)
        home.weekdays.remove(today)
        state.updateTemplate(home)
        XCTAssertEqual(state.plannedDayTypes(on: morning), [.office])
        XCTAssertEqual(state.dayTypeGuess(now: morning).dayType, .office)
        XCTAssertTrue(state.isMorningDue(at: morning))
    }

    func testNotTodayMeansNotAgainToday() {
        let state = makeState()
        state.skipMorning(now: morning)
        XCTAssertFalse(state.isMorningDue(at: morning))
        XCTAssertNil(state.todayPlan)
    }

    func testClosingWithoutAnsweringAsksAgainLater() {
        let state = makeState()
        state.deferMorning(now: morning)
        XCTAssertFalse(state.isMorningDue(at: morning.addingTimeInterval(10 * 60)))
        XCTAssertTrue(state.isMorningDue(at: morning.addingTimeInterval(31 * 60)))
    }

    /// An office day has no standing desk, so a focus session doesn't run the
    /// sit/stand clock.
    func testAnOfficeDayTurnsSitStandOff() {
        let state = makeState()
        state.startDay(as: .office, now: Date())
        state.endSession()
        state.selectedTypeId = "focus"
        state.selectPreset(30)
        state.startSession()
        XCTAssertFalse(state.sitStandManager.isActive)
    }

    func testADifferentDayIsLeftOutOfLearning() {
        let state = makeState()
        state.startDay(as: .different, now: Date())
        XCTAssertTrue(state.todayContext.isUnusual)
        XCTAssertTrue(state.dayContextStore.startedDays().isEmpty)
    }
}


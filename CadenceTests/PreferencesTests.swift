import XCTest
@testable import Cadence

/// The settings store, and the one question the rest of the app asks it:
/// whether now counts as working hours.
final class PreferencesTests: XCTestCase {

    private func store() -> PreferencesStore {
        PreferencesStore(persisted: false)
    }

    private func date(_ weekday: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        // 4 Jan 2027 is a Monday, so weekday 2 lands on it and the rest follow.
        var components = DateComponents()
        components.year = 2027
        components.month = 1
        components.day = 4 + (weekday - 2)
        components.hour = hour
        components.minute = minute
        let date = Calendar.current.date(from: components)
        XCTAssertNotNil(date)
        XCTAssertEqual(Calendar.current.component(.weekday, from: date!), weekday)
        return date!
    }

    func testDefaultsMatchTheValuesTheAppUsedBeforeTheyWereSettable() {
        let preferences = store()
        XCTAssertEqual(TimeInterval(preferences.sitMinutes) * 60, Constants.SitStand.sitDuration)
        XCTAssertEqual(TimeInterval(preferences.standMinutes) * 60, Constants.SitStand.standDuration)
        XCTAssertEqual(preferences.focusBlockMinutes, Constants.Suggestions.focusBlockMinutes)
        XCTAssertEqual(preferences.breakBlockMinutes, Constants.Suggestions.breakMinutes)
        XCTAssertEqual(preferences.workdayStartMinute, 8 * 60)
        XCTAssertEqual(preferences.workdayEndMinute, 16 * 60)
        XCTAssertFalse(preferences.idleNudgesEnabled, "the idle reminder is opt-in")
        XCTAssertTrue(preferences.workdayWeekdaysOnly)
        XCTAssertFalse(preferences.hasCompletedOnboarding)
    }

    func testWorkdayWindowCoversItsOwnHoursAndNothingElse() {
        let preferences = store()
        XCTAssertFalse(preferences.isWithinWorkday(date(2, 7, 59)))
        XCTAssertTrue(preferences.isWithinWorkday(date(2, 8)))
        XCTAssertTrue(preferences.isWithinWorkday(date(2, 15, 59)))
        // The end is exclusive: 4pm is when the window shuts, not its last minute.
        XCTAssertFalse(preferences.isWithinWorkday(date(2, 16)))
    }

    func testWeekdaysOnlySilencesTheWeekend() {
        let preferences = store()
        XCTAssertFalse(preferences.isWithinWorkday(date(7, 10)))  // Saturday
        XCTAssertFalse(preferences.isWithinWorkday(date(1, 10)))  // Sunday
        preferences.workdayWeekdaysOnly = false
        XCTAssertTrue(preferences.isWithinWorkday(date(7, 10)))
        XCTAssertTrue(preferences.isWithinWorkday(date(1, 10)))
    }

    /// A window whose start is after its end is a night shift, not a mistake.
    func testWindowWrappingPastMidnight() {
        let preferences = store()
        preferences.workdayWeekdaysOnly = false
        preferences.workdayStartMinute = 22 * 60
        preferences.workdayEndMinute = 6 * 60
        XCTAssertTrue(preferences.isWithinWorkday(date(3, 23)))
        XCTAssertTrue(preferences.isWithinWorkday(date(3, 2)))
        XCTAssertFalse(preferences.isWithinWorkday(date(3, 12)))
    }

    /// Dragging both ends together is how you switch the window off, so it
    /// must not read as "all day".
    func testEmptyWindowIsAlwaysOutside() {
        let preferences = store()
        preferences.workdayWeekdaysOnly = false
        preferences.workdayStartMinute = 9 * 60
        preferences.workdayEndMinute = 9 * 60
        XCTAssertFalse(preferences.isWithinWorkday(date(3, 9)))
        XCTAssertFalse(preferences.isWithinWorkday(date(3, 3)))
    }

    func testValuesAreHeldInsideTheirRange() {
        let preferences = store()
        preferences.sitMinutes = 10_000
        XCTAssertEqual(preferences.sitMinutes, PreferencesStore.Limits.phaseMinutes.upperBound)
        preferences.standMinutes = 0
        XCTAssertEqual(preferences.standMinutes, PreferencesStore.Limits.phaseMinutes.lowerBound)
        preferences.idleAfterMinutes = -5
        XCTAssertEqual(preferences.idleAfterMinutes, PreferencesStore.Limits.idleAfterMinutes.lowerBound)
    }

    func testPostureLimitsFollowTheMinuteSettings() {
        let preferences = store()
        preferences.sitMinutes = 45
        preferences.standMinutes = 15
        XCTAssertEqual(preferences.postureLimits.sit, 45 * 60)
        XCTAssertEqual(preferences.postureLimits.stand, 15 * 60)
    }

    func testChangesFireTheCallbackTheClockListensOn() {
        let preferences = store()
        var fired = 0
        preferences.onChange = { fired += 1 }
        preferences.sitMinutes = 40
        preferences.suggestionsEnabled = false
        XCTAssertEqual(fired, 2)
    }

    /// Writing a clamped setting used to recurse until the stack ran out:
    /// `@Observable` rewrites a stored property as a computed one, so
    /// `value = clamp(value)` inside `didSet` goes back through the setter
    /// instead of quietly assigning. Every stepper in Settings and onboarding
    /// drove one of these, so the app crashed on the first nudge of any of
    /// them. A value already in range is the case that looped forever.
    func testWritingASettingAlreadyInRangeDoesNotRecurse() {
        let preferences = store()
        var saves = 0
        preferences.onChange = { saves += 1 }

        preferences.sitMinutes = 40          // in range: nothing to clamp
        XCTAssertEqual(preferences.sitMinutes, 40)
        preferences.workdayStartMinute = 9 * 60
        XCTAssertEqual(preferences.workdayStartMinute, 9 * 60)
        preferences.breakBlockMinutes = 20
        XCTAssertEqual(preferences.breakBlockMinutes, 20)

        XCTAssertEqual(saves, 3, "one save per write, not one per bounce")
    }

    /// And the clamping path saves once too, not once per pass through it.
    func testAClampedWriteStillSavesExactlyOnce() {
        let preferences = store()
        var saves = 0
        preferences.onChange = { saves += 1 }

        preferences.sitMinutes = 10_000
        XCTAssertEqual(preferences.sitMinutes, PreferencesStore.Limits.phaseMinutes.upperBound)
        XCTAssertEqual(saves, 1)
    }

    func testResetHandsBackAFirstRun() {
        let preferences = store()
        preferences.hasCompletedOnboarding = true
        preferences.sitMinutes = 20
        preferences.resetToDefaults()
        XCTAssertFalse(preferences.hasCompletedOnboarding)
        XCTAssertEqual(preferences.sitMinutes, PreferencesStore.Default.sitMinutes)
    }

    func testEveryFeatureStartsOn() {
        let preferences = store()
        XCTAssertTrue(preferences.sessionsEnabled)
        XCTAssertTrue(preferences.habitsEnabled)
        XCTAssertTrue(preferences.sleepEnabled)
        XCTAssertTrue(preferences.plansDay)
    }

    /// A file written before the switches existed has every part in use.
    func testOlderFileReadsWithEveryFeatureOn() throws {
        let stored = try JSONDecoder().decode(PreferencesStore.Stored.self,
                                              from: Data(#"{"sitMinutes": 30}"#.utf8))
        XCTAssertTrue(stored.sessionsEnabled)
        XCTAssertTrue(stored.habitsEnabled)
        XCTAssertTrue(stored.sleepEnabled)
    }

    /// The plan is made of sessions: with them off nothing is planned, and
    /// the level chosen is still there when they come back.
    func testSessionsOffSwitchesThePlannerOffWithoutForgettingItsLevel() {
        let preferences = store()
        preferences.autopilotLevel = .suggest
        preferences.sessionsEnabled = false
        XCTAssertEqual(preferences.pilotLevel, .off)
        XCTAssertFalse(preferences.plansDay)
        XCTAssertEqual(preferences.autopilotLevel, .suggest)
        preferences.sessionsEnabled = true
        XCTAssertEqual(preferences.pilotLevel, .suggest)
    }

    func testPlannerSwitchRestoresTheDefaultLevelFromOff() {
        let preferences = store()
        LanternFeature.planner.set(false, in: preferences)
        XCTAssertEqual(preferences.autopilotLevel, .off)
        LanternFeature.planner.set(true, in: preferences)
        XCTAssertEqual(preferences.autopilotLevel, PreferencesStore.Default.autopilotLevel)
        // Already on at a level of its own: switching on again leaves it.
        preferences.autopilotLevel = .suggest
        LanternFeature.planner.set(true, in: preferences)
        XCTAssertEqual(preferences.autopilotLevel, .suggest)
    }

    func testResetSwitchesEveryFeatureBackOn() {
        let preferences = store()
        preferences.sessionsEnabled = false
        preferences.habitsEnabled = false
        preferences.sleepEnabled = false
        preferences.resetToDefaults()
        XCTAssertTrue(preferences.sessionsEnabled)
        XCTAssertTrue(preferences.habitsEnabled)
        XCTAssertTrue(preferences.sleepEnabled)
    }
}

/// The stepper's arithmetic, which has to cope with a value that isn't on the
/// grid its steps land on.
final class SettingStepperTests: XCTestCase {

    private func stepper(_ value: Int, range: ClosedRange<Int>, step: Int) -> SettingStepper {
        SettingStepper(label: "Test", value: .constant(value), range: range, step: step)
    }

    func testStepsLandOnMultiplesOfTheStep() {
        let onGrid = stepper(50, range: 5...180, step: 5)
        XCTAssertEqual(onGrid.neighbour(up: true), 55)
        XCTAssertEqual(onGrid.neighbour(up: false), 45)
    }

    /// The value the old hard-coded default happened to be isn't always a
    /// multiple of the step the control now uses.
    func testAValueOffTheGridStepsOntoIt() {
        let offGrid = stepper(7, range: 1...120, step: 5)
        XCTAssertEqual(offGrid.neighbour(up: true), 10)
        XCTAssertEqual(offGrid.neighbour(up: false), 5)
    }

    func testBoundsAreReachableEvenWhenTheyAreNotMultiples() {
        // A daily goal of "None", one step below the first real value.
        let goal = stepper(15, range: 0...600, step: 15)
        XCTAssertEqual(goal.neighbour(up: false), 0)
        XCTAssertEqual(stepper(0, range: 0...600, step: 15).neighbour(up: true), 15)

        // An idle delay's floor is a minute, which no step lands on.
        let idle = stepper(5, range: 1...120, step: 5)
        XCTAssertEqual(idle.neighbour(up: false), 1)
        XCTAssertEqual(stepper(1, range: 1...120, step: 5).neighbour(up: true), 5)
    }

    /// At either end the step is a no-op, which is also what greys the button.
    func testStepsStopAtTheEnds() {
        XCTAssertEqual(stepper(180, range: 5...180, step: 5).neighbour(up: true), 180)
        XCTAssertEqual(stepper(5, range: 5...180, step: 5).neighbour(up: false), 5)
    }
}

extension PreferencesTests {
    /// Breaks default to five minutes now. A file still on the old ten-minute
    /// default moves to five once; a length chosen since is kept.
    func testTheOldTenMinuteBreakDefaultMovesToFive() throws {
        XCTAssertEqual(PreferencesStore.Default.breakBlockMinutes, 5)
        let old = try JSONDecoder().decode(PreferencesStore.Stored.self,
                                           from: Data(#"{"breakBlockMinutes":10}"#.utf8))
        XCTAssertEqual(PreferencesStore.migrated(old).breakBlockMinutes, 5)

        let chosen = try JSONDecoder().decode(PreferencesStore.Stored.self,
                                              from: Data(#"{"breakBlockMinutes":15}"#.utf8))
        XCTAssertEqual(PreferencesStore.migrated(chosen).breakBlockMinutes, 15)

        let current = try JSONDecoder().decode(PreferencesStore.Stored.self,
                                               from: Data(#"{"breakBlockMinutes":10,"breakDefaultRevision":1}"#.utf8))
        XCTAssertEqual(PreferencesStore.migrated(current).breakBlockMinutes, 10)
    }
}

import XCTest
@testable import Cadence

final class DaySetupTests: XCTestCase {

    func testTheHomeDayStartsWithItsWorkoutBeforeLunch() {
        let setup = DaySetup.usual(from: .defaults(for: .home))
        XCTAssertEqual(setup.workout, .beforeLunch)
        XCTAssertEqual(setup.workoutMinute, 11 * 60)
        XCTAssertEqual(setup.lunchMinute, 12 * 60, "lunch straight after the hour's workout")
    }

    func testTheOfficeDayStartsWithNoWorkout() {
        let setup = DaySetup.usual(from: .defaults(for: .office))
        XCTAssertEqual(setup.workout, .none)
        XCTAssertEqual(setup.lunchMinute, 12 * 60 + 30)
    }

    func testBeforeAndAfterLunchPutTheWorkoutAgainstIt() {
        var setup = DaySetup.usual(from: .defaults(for: .office))
        setup.setWorkout(.beforeLunch)
        XCTAssertEqual(setup.workoutMinute, 12 * 60 + 30 - 60)
        setup.setWorkout(.afterLunch)
        XCTAssertEqual(setup.workoutMinute, 12 * 60 + 30 + 45)
    }

    func testMovingLunchTakesTheWorkoutAlong() {
        var setup = DaySetup.usual(from: .defaults(for: .home))
        setup.setLunchMinute(13 * 60)
        XCTAssertEqual(setup.workoutMinute, 12 * 60)
        XCTAssertEqual(setup.workout, .beforeLunch)
    }

    func testMovingTheWorkoutPastLunchMakesItAfterLunch() {
        var setup = DaySetup.usual(from: .defaults(for: .home))
        setup.setWorkoutMinute(14 * 60)
        XCTAssertEqual(setup.workout, .afterLunch)
    }

    func testAppliedPutsBothAtTheirTimesAndDropsANoWorkout() {
        let template = DayTemplate.defaults(for: .home)
        var setup = DaySetup.usual(from: template)
        setup.setWorkout(.afterLunch)
        let applied = setup.applied(to: template, mealTypeId: "eat", workoutTypeId: "move")
        XCTAssertEqual(applied.anchors.map(\.id), ["lunch", "workout"])
        XCTAssertEqual(applied.anchors[0].timing, .at(minute: 12 * 60))
        XCTAssertEqual(applied.anchors[1].timing, .at(minute: 12 * 60 + 45))

        setup.setWorkout(.none)
        XCTAssertEqual(setup.applied(to: template, mealTypeId: "eat", workoutTypeId: "move").anchors.map(\.id),
                       ["lunch"])
    }

    func testAWorkoutIsAddedToADayThatHadNone() {
        let template = DayTemplate.defaults(for: .office)
        var setup = DaySetup.usual(from: template)
        setup.setWorkout(.beforeLunch)
        let applied = setup.applied(to: template, mealTypeId: "eat", workoutTypeId: "move")
        XCTAssertEqual(applied.anchors.map(\.id), ["workout", "lunch"])
        XCTAssertEqual(applied.anchors[0].typeId, "move")
    }

    func testTheDayKeepsItsSetupThroughCoding() throws {
        var setup = DaySetup.usual(from: .defaults(for: .home))
        setup.setWorkout(.afterLunch)
        let context = DayContext(dateKey: "2026-11-26", setup: setup)
        let decoded = try JSONDecoder().decode(DayContext.self, from: JSONEncoder().encode(context))
        XCTAssertEqual(decoded.setup, setup)
    }
}

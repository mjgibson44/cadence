import XCTest
@testable import Cadence

final class LearnerTests: XCTestCase {

    private let calendar = Calendar.current

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: Date()))!
    }

    private func at(_ offset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day(offset))!
    }

    private func context(_ offset: Int, _ type: DayType = .home, unusual: Bool = false) -> DayContext {
        DayContext(dateKey: DayRows.key(for: day(offset)), dayType: type, isUnusual: unusual,
                   startedAt: at(offset, 8))
    }

    private func move(_ offset: Int, _ hour: Int, _ minute: Int) -> SessionEntry {
        SessionEntry(id: UUID(), category: "move", durationSeconds: 3600,
                     startDate: at(offset, hour, minute), endDate: at(offset, hour + 1, minute))
    }

    private func learn(contexts: [DayContext], events: [PilotEvent] = [], days: [DailyStats] = [],
                       type: DayType = .home, focus: Int = 50) -> Learning {
        Learner.learn(Learner.Input(
            dayType: type, template: .defaults(for: type), events: events,
            contexts: Dictionary(uniqueKeysWithValues: contexts.map { ($0.dateKey, $0) }),
            days: days, focusTypeId: "focus", breakTypeId: "break",
            currentFocusMinutes: focus, currentBreakMinutes: 10, currentSitMinutes: 50, today: Date()))
    }

    func testNothingIsLearnedFromNoDays() {
        XCTAssertEqual(learn(contexts: []), .empty)
    }

    /// Where the workout really happens, on normal home days only: the
    /// unusual days' early workouts and the office days' don't move it.
    func testTheWorkoutDriftsToWhenItActuallyHappens() throws {
        var contexts = (1...6).map { context($0) }
        var days = (1...6).map { DailyStats(date: DayRows.key(for: day($0)), sessionLog: [move($0, 11, 25)]) }
        for offset in 7...9 {
            contexts.append(context(offset, unusual: true))
            days.append(DailyStats(date: DayRows.key(for: day(offset)), sessionLog: [move(offset, 9, 30)]))
        }
        for offset in 10...14 {
            contexts.append(context(offset, .office))
            days.append(DailyStats(date: DayRows.key(for: day(offset)), sessionLog: [move(offset, 9, 30)]))
        }
        let workout = try XCTUnwrap(learn(contexts: contexts, days: days).anchorMinutes["workout"])
        XCTAssertEqual(workout.value, 11 * 60 + 25)
        XCTAssertEqual(workout.samples, 6)
    }

    func testASmallDifferenceIsNotWorthMovingFor() {
        let contexts = (1...6).map { context($0) }
        let days = (1...6).map { DailyStats(date: DayRows.key(for: day($0)), sessionLog: [move($0, 11, 5)]) }
        XCTAssertNil(learn(contexts: contexts, days: days).anchorMinutes["workout"])
    }

    func testTheUsualStartTime() throws {
        let contexts = (1...6).map { context($0) }
        let events = (1...6).map { PilotEvent(at: at($0, 8, 12), kind: .dayStarted(restObserved: true)) }
        let start = try XCTUnwrap(learn(contexts: contexts, events: events).startMinute)
        XCTAssertEqual(start.value, 8 * 60 + 10)
    }

    /// Finished 60m blocks, abandoned 50m ones: 60m should be what wins, and
    /// the explanation should say so.
    func testFocusLengthFollowsWhatGetsFinished() throws {
        let contexts = (1...10).map { context($0) }
        var events: [PilotEvent] = []
        for offset in 1...10 {
            events.append(PilotEvent(at: at(offset, 10), kind: .sessionEnded(
                typeId: "focus", plannedSeconds: 3600, elapsedSeconds: 3700, via: .autopilot, kept: true)))
            events.append(PilotEvent(at: at(offset, 14), kind: .sessionEnded(
                typeId: "focus", plannedSeconds: 3000, elapsedSeconds: 900, via: .end, kept: true)))
        }
        let focus = try XCTUnwrap(learn(contexts: contexts, events: events).focusMinutes)
        XCTAssertTrue(focus.because.contains("60m has worked best") || focus.because.hasPrefix("60m focus blocks"),
                      focus.because)
        XCTAssertTrue(Learner.focusArms.contains(focus.value))
    }

    func testTheSameDayAlwaysDrawsTheSameLength() {
        let contexts = (1...10).map { context($0) }
        let events = (1...10).map { PilotEvent(at: at($0, 10), kind: .sessionEnded(
            typeId: "focus", plannedSeconds: 3000, elapsedSeconds: 3000, via: .autopilot, kept: true)) }
        XCTAssertEqual(learn(contexts: contexts, events: events).focusMinutes,
                       learn(contexts: contexts, events: events).focusMinutes)
    }

    func testPuttingOffStandUpPromptsSuggestsSittingLonger() throws {
        let contexts = (1...5).map { context($0) }
        var events: [PilotEvent] = []
        for offset in 1...5 {
            events.append(PilotEvent(at: at(offset, 9), kind: .posturePrompted(to: .stand)))
            events.append(PilotEvent(at: at(offset, 9, 1), kind: .postureSnoozed(phase: .sit)))
            events.append(PilotEvent(at: at(offset, 14), kind: .posturePrompted(to: .stand)))
            events.append(PilotEvent(at: at(offset, 14, 1), kind: .postureSwitched(to: .stand, prompted: true)))
        }
        XCTAssertEqual(try XCTUnwrap(learn(contexts: contexts, events: events).sitAdjustment).value, 10)
    }

    func testSkippedBreaksSuggestShorterOnes() throws {
        let contexts = (1...5).map { context($0) }
        var events: [PilotEvent] = []
        for offset in 1...5 {
            events.append(PilotEvent(at: at(offset, 9), kind: .sessionStarted(
                typeId: "break", plannedSeconds: 600, via: .autopilot, suggestedTypeId: nil, suggestedSeconds: nil)))
            events.append(PilotEvent(at: at(offset, 9, 2), kind: .breakInterrupted))
            events.append(PilotEvent(at: at(offset, 14), kind: .pilotSkipped(typeId: "break", snoozed: false)))
        }
        XCTAssertEqual(try XCTUnwrap(learn(contexts: contexts, events: events).breakMinutes).value, 5)
    }
}

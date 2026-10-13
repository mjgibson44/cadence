import XCTest
@testable import Cadence

/// What the phone hands the system before it's put away: each prompt the
/// day would make, at the moment it would make it.
final class RemindersTests: XCTestCase {

    private let nine = Calendar.current.startOfDay(for: Date()).addingTimeInterval(9 * 3600)

    private func at(_ minutes: Double) -> Date { nine.addingTimeInterval(minutes * 60) }

    private func block(_ id: String, _ from: Double, _ to: Double, _ typeId: String,
                       source: PlannedBlock.Source = .focus) -> PlannedBlock {
        PlannedBlock(id: id, start: at(from), end: at(to), typeId: typeId, title: typeId.capitalized, source: source)
    }

    private func input(now: Date, session: Session? = nil, posture: PostureState? = nil,
                       plan: [PlannedBlock]? = nil, dayEnd: Date? = nil, quiet: Date? = nil) -> Reminders.Input {
        Reminders.Input(now: now, session: session, posture: posture,
                        plan: plan.map { DayPlan(blocks: $0, notes: []) }, dayEnd: dayEnd,
                        quietUntil: quiet, typeName: { $0.capitalized })
    }

    private func focus(from: Double, to: Double) -> Session {
        Session(typeId: "focus", mode: .focus, totalDuration: (to - from) * 60,
                startDate: at(from), targetEndDate: at(to))
    }

    func testTheSessionsEndIsSaidAtItsEnd() {
        let reminders = Reminders.make(input(now: at(10), session: focus(from: 0, to: 45)))
        XCTAssertEqual(reminders.map(\.kind), [.sessionEnd])
        XCTAssertEqual(reminders.first?.fireDate, at(45))
        XCTAssertEqual(reminders.first?.title, "Focus is done")
    }

    func testTheNextStandUpIsWhenThePhaseRunsOut() {
        var posture = PostureState.fresh(limits: PostureLimits(sit: 30 * 60, stand: 15 * 60))
        posture.anchor = at(0)
        posture.carryOver = 5 * 60
        let reminders = Reminders.make(input(now: at(10), posture: posture))
        XCTAssertEqual(reminders.map(\.kind), [.posture])
        XCTAssertEqual(reminders.first?.fireDate, at(25), "thirty minutes sitting, five of them banked")
        XCTAssertEqual(reminders.first?.action, .stand)

        posture.promptFired = true
        XCTAssertTrue(Reminders.make(input(now: at(10), posture: posture)).isEmpty,
                      "already asked — the app is saying it")
    }

    func testAPausedClockSaysNothing() {
        var posture = PostureState.fresh()
        posture.anchor = nil
        XCTAssertTrue(Reminders.make(input(now: at(10), posture: posture)).isEmpty)
    }

    func testThePlanIsWalkedForwardAsIfFollowed() {
        let plan = [
            block("f1", 0, 60, "focus"),
            block("r1", 60, 65, "break", source: .rest),
            block("f2", 65, 110, "focus"),
        ]
        let reminders = Reminders.make(input(now: at(10), session: focus(from: 0, to: 60),
                                             plan: plan, dayEnd: at(120)))
        let plans = reminders.filter { $0.kind == .plan }
        XCTAssertEqual(plans.map(\.typeId), ["break", "focus"])
        XCTAssertEqual(plans.map(\.action), [.switchTo, .switchTo])
        XCTAssertEqual(plans.first?.fireDate, at(60), "at the session's own end")
        XCTAssertEqual(plans.first?.title, "Time for a break")
        XCTAssertEqual(plans.last?.fireDate, at(65))
        XCTAssertFalse(reminders.contains { $0.kind == .sessionEnd },
                       "the plan already says what happens when the session ends — one notification, not two")
        XCTAssertEqual(reminders.last?.kind, .dayEnd)
        XCTAssertEqual(reminders.last?.fireDate, at(120))
    }

    func testWithNothingRunningThePlanStartsBlocks() {
        let plan = [block("f1", 30, 75, "focus")]
        let reminders = Reminders.make(input(now: at(10), plan: plan))
        XCTAssertEqual(reminders.first?.action, .start)
        XCTAssertEqual(reminders.first?.typeId, "focus")
        XCTAssertEqual(reminders.first?.blockEnd, at(75))
    }

    func testAPromptAlreadyDueIsLeftToTheApp() {
        let plan = [block("f1", 0, 60, "focus")]
        let reminders = Reminders.make(input(now: at(10), plan: plan))
        XCTAssertFalse(reminders.contains { $0.kind == .plan })
    }

    func testSnoozedPromptsWaitUntilTheQuietEnds() {
        let plan = [block("f1", 30, 75, "focus")]
        let reminders = Reminders.make(input(now: at(10), plan: plan, quiet: at(40)))
        let first = reminders.first { $0.kind == .plan }
        XCTAssertEqual(first?.typeId, "focus")
        XCTAssertGreaterThanOrEqual(first?.fireDate ?? .distantPast, at(40))
    }

    func testSnoozingAPromptAlreadyDueAsksAgainAfterTheQuiet() {
        let plan = [block("f1", 0, 60, "focus")]
        let reminders = Reminders.make(input(now: at(10), plan: plan, quiet: at(20)))
        let again = reminders.first { $0.kind == .plan }
        XCTAssertEqual(again?.typeId, "focus", "+10m means asked again in ten minutes, not never")
        XCTAssertEqual(again?.fireDate, at(20))
    }

    func testIdsStayPutAsTheDayIsWorkedOutAgain() {
        let plan = [block("r1", 60, 65, "break", source: .rest)]
        let early = Reminders.make(input(now: at(10), session: focus(from: 0, to: 60), plan: plan))
        let later = Reminders.make(input(now: at(30), session: focus(from: 0, to: 60), plan: plan))
        XCTAssertEqual(early.map(\.id), later.map(\.id),
                       "one about to fire is left to fire rather than replaced, by id")
    }
}

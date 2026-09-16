import XCTest
@testable import Cadence

/// The sit/stand ratio once it became a setting: that it reaches the clock,
/// that it travels with the clock, and that a record written before it
/// existed still decodes.
final class PostureLimitsTests: XCTestCase {

    func testClockRunsToTheLimitsItIsGiven() {
        let manager = SitStandManager()
        manager.setLimits(PostureLimits(sit: 30 * 60, stand: 5 * 60))
        manager.start()
        XCTAssertEqual(manager.phaseRemaining, 30 * 60, accuracy: 1)
    }

    /// Changing the ratio mid-phase moves the boundary and leaves the elapsed
    /// time alone — the day's totals are a record of what happened and must
    /// not shift because a setting did.
    func testChangingTheRatioKeepsElapsedTimeAndMovesTheBoundary() {
        let manager = SitStandManager()
        manager.start()
        let before = manager.totalSittingSeconds
        manager.setLimits(PostureLimits(sit: 20 * 60, stand: 10 * 60))
        XCTAssertEqual(manager.totalSittingSeconds, before, accuracy: 1)
        XCTAssertEqual(manager.phaseRemaining, 20 * 60, accuracy: 1)
    }

    /// Shortening the current phase past where you already are should ask you
    /// to switch, not quietly skip the prompt for that phase.
    func testShorteningAPhaseYouArePastPromptsOnTheNextTick() {
        let manager = SitStandManager()
        var prompted: PosturePhase?
        manager.onPromptSwitch = { prompted = $0 }
        // A phase that started ten minutes ago, restored rather than started,
        // so there is elapsed time to be past.
        var state = PostureState.fresh()
        state.anchor = Date().addingTimeInterval(-10 * 60)
        manager.apply(state)
        manager.start()
        XCTAssertNil(prompted)

        manager.setLimits(PostureLimits(sit: 5 * 60, stand: 10 * 60))
        manager.tick()
        XCTAssertEqual(prompted, .stand)
    }

    func testLimitsTravelWithTheClockToAnotherDevice() {
        let sender = SitStandManager()
        sender.setLimits(PostureLimits(sit: 45 * 60, stand: 15 * 60))
        sender.start()

        let receiver = SitStandManager()
        receiver.apply(sender.snapshot)
        XCTAssertEqual(receiver.limits, PostureLimits(sit: 45 * 60, stand: 15 * 60))
        XCTAssertEqual(receiver.phaseRemaining, 45 * 60, accuracy: 2)
    }

    func testARecordWrittenBeforeTheRatioWasSettableDecodesToTheDefaults() throws {
        // Exactly the fields the old struct encoded, and nothing else.
        let json = """
        {
          "phase": "sit",
          "carryOver": 120,
          "sittingBefore": 120,
          "standingBefore": 0,
          "promptFired": false,
          "recordedStanding": 0,
          "day": \(Date().timeIntervalSinceReferenceDate)
        }
        """
        let state = try JSONDecoder().decode(PostureState.self, from: Data(json.utf8))
        XCTAssertEqual(state.limits, .standard)
        XCTAssertEqual(state.phaseLimit, Constants.SitStand.sitDuration)
    }

    func testLimitsSurviveAnEncodeAndDecodeRound() throws {
        var state = PostureState.fresh(limits: PostureLimits(sit: 25 * 60, stand: 5 * 60))
        state.carryOver = 90
        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(PostureState.self, from: data)
        XCTAssertEqual(decoded, state)
        XCTAssertEqual(decoded.limits.sit, 25 * 60)
    }
}

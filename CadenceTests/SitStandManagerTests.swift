import XCTest
@testable import Cadence

final class SitStandManagerTests: XCTestCase {

    func testStartActivatesWithSitPhase() {
        let manager = SitStandManager()
        manager.start()
        XCTAssertTrue(manager.isActive)
        XCTAssertEqual(manager.currentPhase, .sit)
        _ = manager.stop()
    }

    func testStopReturnsStandingTime() {
        let manager = SitStandManager()
        manager.start()
        let standing = manager.stop()
        XCTAssertEqual(standing, 0, accuracy: 0.1)
        XCTAssertFalse(manager.isActive)
    }

    func testToggleSwitchesPhase() {
        let manager = SitStandManager()
        manager.start()
        XCTAssertEqual(manager.currentPhase, .sit)
        manager.toggle()
        XCTAssertEqual(manager.currentPhase, .stand)
        manager.toggle()
        XCTAssertEqual(manager.currentPhase, .sit)
        _ = manager.stop()
    }

    func testPosturePhaseToggle() {
        XCTAssertEqual(PosturePhase.sit.next, .stand)
        XCTAssertEqual(PosturePhase.stand.next, .sit)
    }

    func testTickAccumulatesSittingTime() {
        let manager = SitStandManager()
        manager.start()
        // Simulate a small delay
        Thread.sleep(forTimeInterval: 0.05)
        manager.tick()
        XCTAssertGreaterThan(manager.totalSittingSeconds, 0)
        XCTAssertEqual(manager.totalStandingSeconds, 0, accuracy: 0.01)
        _ = manager.stop()
    }

    func testTickAccumulatesStandingTime() {
        let manager = SitStandManager()
        manager.start()
        manager.toggle() // switch to standing
        Thread.sleep(forTimeInterval: 0.05)
        manager.tick()
        XCTAssertGreaterThan(manager.totalStandingSeconds, 0)
        _ = manager.stop()
    }

    func testSitStandConfig() {
        XCTAssertEqual(Constants.SitStand.sitDuration, 3000) // 50 * 60
        XCTAssertEqual(Constants.SitStand.standDuration, 600) // 10 * 60
    }
}

/// The clock is a function of stored anchors, not of when this device happened
/// to start counting — which is what let the Mac and the phone show different
/// times until stand.
final class PostureStateTests: XCTestCase {

    private func running(_ phase: PosturePhase, startedAgo: TimeInterval) -> PostureState {
        var state = PostureState.fresh()
        state.phase = phase
        state.anchor = Date().addingTimeInterval(-startedAgo)
        return state
    }

    func testAppliedClockKeepsItsRunningAnchor() {
        let manager = SitStandManager()
        manager.apply(running(.sit, startedAgo: 30 * 60))
        manager.start()
        manager.tick()

        XCTAssertEqual(manager.phaseRemaining, 20 * 60, accuracy: 2,
                       "starting must not re-anchor a phase another device is already running")
        XCTAssertEqual(manager.totalSittingSeconds, 30 * 60, accuracy: 2)
        _ = manager.stop()
    }

    func testRelaunchResumesTheSameRemainingTime() {
        let before = SitStandManager()
        before.apply(running(.stand, startedAgo: 4 * 60))
        before.start()
        before.tick()

        // Quit and come back: only the snapshot survives.
        let data = try! JSONEncoder().encode(before.snapshot)
        let after = SitStandManager()
        after.apply(try! JSONDecoder().decode(PostureState.self, from: data))
        after.start()
        after.tick()

        XCTAssertEqual(after.currentPhase, .stand)
        XCTAssertEqual(after.phaseRemaining, before.phaseRemaining, accuracy: 2,
                       "a relaunch must not restart the phase at its full length")
    }

    func testClockFromAnEarlierDayIsIgnored() {
        let manager = SitStandManager()
        var yesterday = running(.stand, startedAgo: 5 * 60)
        yesterday.day = Date().addingTimeInterval(-24 * 60 * 60)
        manager.apply(yesterday)

        XCTAssertEqual(manager.currentPhase, .sit, "yesterday's clock belongs to yesterday's stats")
        XCTAssertEqual(manager.totalStandingSeconds, 0, accuracy: 0.01)
    }

    func testAnchorAheadOfThisDevicesClockDoesNotRunBackwards() {
        let manager = SitStandManager()
        manager.apply(running(.sit, startedAgo: -120))   // other device's clock is ahead
        manager.start()
        manager.tick()

        XCTAssertEqual(manager.currentPhaseElapsed, 0, accuracy: 0.5)
        XCTAssertEqual(manager.phaseRemaining, Constants.SitStand.sitDuration, accuracy: 0.5)
        _ = manager.stop()
    }

    func testDismissSnoozesTenMinutesWithoutLosingTotals() {
        let manager = SitStandManager()
        manager.apply(running(.sit, startedAgo: 50 * 60))
        manager.start()
        manager.tick()
        manager.dismissPrompt()

        XCTAssertEqual(manager.phaseRemaining, 10 * 60, accuracy: 2)
        XCTAssertEqual(manager.totalSittingSeconds, 50 * 60, accuracy: 2,
                       "snoozing rewinds the phase, not the day's sitting total")
        _ = manager.stop()
    }

    func testAlreadyOverTheLimitPromptsOnceNotEveryTick() {
        let manager = SitStandManager()
        var fired = 0
        manager.onPromptSwitch = { _ in fired += 1 }
        manager.apply(running(.sit, startedAgo: 60 * 60))
        manager.start()                                  // already past 50 min
        manager.tick()
        manager.tick()

        XCTAssertEqual(fired, 1, "past the limit but never asked: ask once")
        _ = manager.stop()
    }

    func testPromptAnotherDeviceIsShowingIsNotRepeated() {
        let manager = SitStandManager()
        var fired = 0
        manager.onPromptSwitch = { _ in fired += 1 }
        var asked = running(.sit, startedAgo: 60 * 60)
        asked.promptFired = true
        manager.apply(asked)
        manager.start()
        manager.tick()

        XCTAssertEqual(fired, 0, "a phase the user was already prompted about must not re-prompt")
        _ = manager.stop()
    }

    /// The day this was found: the prompt fired near the end of a session,
    /// the session ended unanswered, and no session after it asked again.
    func testPromptUnansweredWhenTheSessionEndsAsksAgainNextSession() {
        let manager = SitStandManager()
        var fired = 0
        manager.onPromptSwitch = { _ in fired += 1 }
        manager.apply(running(.sit, startedAgo: 55 * 60))
        manager.start()
        manager.tick()
        XCTAssertEqual(fired, 1)

        _ = manager.stop()                               // ended, prompt unanswered
        manager.start()                                  // the next focus session
        manager.tick()
        XCTAssertEqual(fired, 2, "the next session has to ask again")
        manager.tick()
        XCTAssertEqual(fired, 2)
        _ = manager.stop()
    }

    func testChangesAnnounceThemselvesButTicksDoNot() {
        let manager = SitStandManager()
        var changes = 0
        manager.onChange = { changes += 1 }

        manager.start()
        let afterStart = changes
        XCTAssertGreaterThan(afterStart, 0, "starting the clock has to be saved and published")

        manager.tick()
        XCTAssertEqual(changes, afterStart, "a tick derives nothing the other device can't")

        manager.toggle()
        XCTAssertGreaterThan(changes, afterStart)
        _ = manager.stop()
    }

    func testStandingIsRecordedOnceAcrossDevices() {
        let manager = SitStandManager()
        manager.apply(running(.stand, startedAgo: 6 * 60))
        manager.start()
        manager.tick()

        let first = manager.consumeStandingForRecord()
        XCTAssertEqual(first, 6 * 60, accuracy: 2)

        // The other device picks the clock up and ends the session there.
        let other = SitStandManager()
        other.apply(manager.snapshot)
        XCTAssertEqual(other.consumeStandingForRecord(), 0, accuracy: 2,
                       "the marker travels with the clock, so standing time isn't logged twice")
    }
}

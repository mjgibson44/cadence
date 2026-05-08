import XCTest
@testable import Cadence

final class TimerEngineTests: XCTestCase {

    func testStartSetsRunning() {
        let engine = TimerEngine()
        engine.start(duration: 60)
        XCTAssertTrue(engine.isRunning)
        XCTAssertGreaterThan(engine.remaining, 59)
        engine.stop()
    }

    func testStopClearsState() {
        let engine = TimerEngine()
        engine.start(duration: 60)
        engine.stop()
        XCTAssertFalse(engine.isRunning)
        XCTAssertEqual(engine.remaining, 0)
    }

    func testCompletionCallbackFires() {
        let engine = TimerEngine()
        let expectation = expectation(description: "Timer completes")

        engine.onComplete = {
            expectation.fulfill()
        }

        engine.start(duration: 0.5)

        waitForExpectations(timeout: 2)
        XCTAssertFalse(engine.isRunning)
    }

    func testTickCallbackFires() {
        let engine = TimerEngine()
        let expectation = expectation(description: "Tick fires")

        engine.onTick = { remaining in
            XCTAssertGreaterThanOrEqual(remaining, 0)
            expectation.fulfill()
        }

        engine.start(duration: 5)

        waitForExpectations(timeout: 2)
        engine.stop()
    }
}

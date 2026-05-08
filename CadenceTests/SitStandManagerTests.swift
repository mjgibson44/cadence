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
        XCTAssertEqual(Constants.SitStand.sitDuration, 2400) // 40 * 60
        XCTAssertEqual(Constants.SitStand.standDuration, 900) // 15 * 60
    }
}

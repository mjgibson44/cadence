import XCTest
@testable import Cadence

final class TimeFormattingTests: XCTestCase {

    func testMmssZero() {
        XCTAssertEqual(TimeFormatting.mmss(0), "00:00")
    }

    func testMmssSeconds() {
        XCTAssertEqual(TimeFormatting.mmss(45), "00:45")
    }

    func testMmssMinutes() {
        XCTAssertEqual(TimeFormatting.mmss(125), "02:05")
    }

    func testMmssLarge() {
        XCTAssertEqual(TimeFormatting.mmss(3661), "61:01")
    }

    func testMmssNegative() {
        XCTAssertEqual(TimeFormatting.mmss(-5), "00:00")
    }

    func testDurationLabel() {
        XCTAssertEqual(TimeFormatting.durationLabel(minutes: 25), "25m")
        XCTAssertEqual(TimeFormatting.durationLabel(minutes: 60), "1h")
        XCTAssertEqual(TimeFormatting.durationLabel(minutes: 90), "1h 30m")
    }

    func testShortDuration() {
        XCTAssertEqual(TimeFormatting.shortDuration(1500), "25m")
        XCTAssertEqual(TimeFormatting.shortDuration(3600), "1h")
        XCTAssertEqual(TimeFormatting.shortDuration(5400), "1h 30m")
    }
}

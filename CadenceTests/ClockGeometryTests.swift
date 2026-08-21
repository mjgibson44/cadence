import SwiftUI
import XCTest
@testable import Cadence

final class ClockGeometryTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    func testFixedDialCardinalPositions() {
        // Fixed 24-hour dial: noon at top (0), 6pm east (0.25), midnight south
        // (0.5), 6am west (0.75).
        let dial = ClockDial()

        XCTAssertEqual(dial.fraction(forMinute: Double(12 * 60)), 0, accuracy: 0.000_001)
        XCTAssertEqual(dial.fraction(forMinute: Double(18 * 60)), 0.25, accuracy: 0.000_001)
        XCTAssertEqual(dial.fraction(forMinute: 0), 0.5, accuracy: 0.000_001)
        XCTAssertEqual(dial.fraction(forMinute: Double(24 * 60)), 0.5, accuracy: 0.000_001)
        XCTAssertEqual(dial.fraction(forMinute: Double(6 * 60)), 0.75, accuracy: 0.000_001)
    }

    func testFixedDialMapsDatesRegardlessOfWorkday() {
        let dial = ClockDial()
        XCTAssertEqual(dial.fraction(for: date(hour: 12), calendar: calendar), 0, accuracy: 0.000_001)
        XCTAssertEqual(dial.fraction(for: date(hour: 15), calendar: calendar), 0.125, accuracy: 0.000_001)
        XCTAssertEqual(dial.fraction(for: date(hour: 9), calendar: calendar), 0.875, accuracy: 0.000_001)
    }

    func testCalendarAndCadenceEventsUseSeparateLanes() {
        let start = date(hour: 10)
        let end = date(hour: 11)
        let calendarEvent = ClockEvent(
            id: "calendar",
            title: "Meeting",
            icon: "calendar",
            startTime: start,
            endTime: end,
            color: .cyan,
            kind: .calendar
        )
        let sessionEvent = ClockEvent(
            id: "session",
            title: "Focus",
            icon: "display",
            startTime: start,
            endTime: end,
            color: .blue,
            kind: .completed
        )

        let layouts = ClockTimeline.layouts(for: [calendarEvent, sessionEvent])
        XCTAssertEqual(layouts.first(where: { $0.id == "calendar" })?.lane, 0)
        XCTAssertEqual(layouts.first(where: { $0.id == "session" })?.lane, 2)
    }

    private func date(hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 8, day: 18, hour: hour, minute: minute))!
    }
}

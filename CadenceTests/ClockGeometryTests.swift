import SwiftUI
import XCTest
@testable import Cadence

final class ClockGeometryTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    func testCardinalTimesMapToExpectedClockFractions() {
        let day = date(hour: 0)

        XCTAssertEqual(ClockGeometry.fraction(of: date(hour: 0), on: day, calendar: calendar), 0, accuracy: 0.000_001)
        XCTAssertEqual(ClockGeometry.fraction(of: date(hour: 6), on: day, calendar: calendar), 0.25, accuracy: 0.000_001)
        XCTAssertEqual(ClockGeometry.fraction(of: date(hour: 12), on: day, calendar: calendar), 0.5, accuracy: 0.000_001)
        XCTAssertEqual(ClockGeometry.fraction(of: date(hour: 18), on: day, calendar: calendar), 0.75, accuracy: 0.000_001)
    }

    func testArcSpanClampsToDayAndAppliesMinimumVisibleLength() throws {
        let day = date(hour: 0)
        let span = try XCTUnwrap(ClockGeometry.span(
            from: date(hour: 23, minute: 59),
            to: calendar.date(byAdding: .day, value: 1, to: date(hour: 0))!,
            on: day,
            minimumFraction: 5.0 / 1_440.0,
            calendar: calendar
        ))

        XCTAssertEqual(span.end, 1, accuracy: 0.000_001)
        XCTAssertEqual(span.end - span.start, 5.0 / 1_440.0, accuracy: 0.000_001)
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
            kind: .calendar,
            scheduleEntryID: nil
        )
        let plannedEvent = ClockEvent(
            id: "planned",
            title: "Focus",
            icon: "display",
            startTime: start,
            endTime: end,
            color: .blue,
            kind: .planned,
            scheduleEntryID: nil
        )

        let layouts = ClockTimeline.layouts(for: [calendarEvent, plannedEvent])
        XCTAssertEqual(layouts.first(where: { $0.id == "calendar" })?.lane, 0)
        XCTAssertEqual(layouts.first(where: { $0.id == "planned" })?.lane, 2)
    }

    private func date(hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 8, day: 18, hour: hour, minute: minute))!
    }
}

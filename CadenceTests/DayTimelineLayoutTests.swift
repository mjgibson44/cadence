import XCTest
@testable import Cadence

final class DayTimelineLayoutTests: XCTestCase {
    private let day = Calendar.current.startOfDay(for: Date(timeIntervalSinceReferenceDate: 800_000_000))

    private func at(_ hour: Double) -> Date {
        day.addingTimeInterval(hour * 3600)
    }

    private func entry(_ from: Double, _ to: Double, isNote: Bool = false) -> DayListItem {
        .entry(SessionEntry(id: UUID(), category: "focus", durationSeconds: (to - from) * 3600,
                            startDate: at(from), endDate: at(to), isNote: isNote))
    }

    private func planned(_ from: Double, _ to: Double) -> DayListItem {
        .planned(PlannedBlock(id: "p\(from)", start: at(from), end: at(to), typeId: "focus",
                              title: "Focus", source: .focus, eventKind: nil))
    }

    private func kinds(_ rows: [DayTimelineRow]) -> [String] {
        rows.map { row in
            switch row.kind {
            case .item: "item"
            case .gap(let isFuture): isFuture ? "free" : "gap"
            case .now: "now"
            }
        }
    }

    // MARK: Heights

    func testTenMinutesOrLessIsOneLineWithNoTime() {
        XCTAssertEqual(DayTimelineLayout.blockHeight(minutes: 5), DayTimelineLayout.minBlockHeight)
        XCTAssertEqual(DayTimelineLayout.blockHeight(minutes: 10), DayTimelineLayout.minBlockHeight)
        XCTAssertFalse(DayTimelineLayout.showsTime(minutes: 10))
        XCTAssertTrue(DayTimelineLayout.showsTime(minutes: 11))
        XCTAssertEqual(DayTimelineLayout.blockHeight(minutes: 15), DayTimelineLayout.twoLineHeight)
    }

    func testLongerSessionsGrowSlowerThanTheirMinutes() {
        let five = DayTimelineLayout.blockHeight(minutes: 5)
        let hour = DayTimelineLayout.blockHeight(minutes: 60)
        let twoHours = DayTimelineLayout.blockHeight(minutes: 120)
        XCTAssertGreaterThan(hour, five * 2, "an hour should read clearly bigger than a break")
        XCTAssertGreaterThan(twoHours, hour)
        XCTAssertLessThan(twoHours, hour * 2, "twice as long is not twice as tall")
    }

    func testFiftyAndSeventyFiveMinutesDrawAtDifferentHeights() {
        XCTAssertLessThan(DayTimelineLayout.blockHeight(minutes: 50),
                          DayTimelineLayout.blockHeight(minutes: 75))
    }

    // MARK: Gaps

    func testBackToBackSessionsHaveNoGapBetweenThem() {
        let rows = DayTimelineLayout.rows(items: [entry(9, 10), entry(10, 11)], now: nil)
        XCTAssertEqual(kinds(rows), ["item", "item"])
    }

    func testAGapUnderFiveMinutesIsLeftToTheRowSpacing() {
        let rows = DayTimelineLayout.rows(items: [entry(9, 10), entry(10.05, 11)], now: nil)
        XCTAssertEqual(kinds(rows), ["item", "item"])
    }

    func testAQuietStretchBecomesOneSpacerWithItsLength() {
        let rows = DayTimelineLayout.rows(items: [entry(9, 10), entry(12, 13)], now: nil)
        XCTAssertEqual(kinds(rows), ["item", "gap", "item"])
        XCTAssertEqual(rows[1].minutes, 120, accuracy: 0.01)
    }

    func testAMomentInsideAGapDoesNotStartTheGapOver() {
        // A note at 11 sits between sessions ending at 10 and starting at 12.
        let rows = DayTimelineLayout.rows(items: [entry(9, 10), entry(11, 11, isNote: true), entry(12, 13)],
                                          now: nil)
        XCTAssertEqual(kinds(rows), ["item", "gap", "item", "gap", "item"])
        XCTAssertEqual(rows[1].minutes, 60, accuracy: 0.01)
        XCTAssertEqual(rows[3].minutes, 60, accuracy: 0.01)
    }

    func testOverlappingSessionsNeverMakeANegativeGap() {
        let rows = DayTimelineLayout.rows(items: [entry(9, 12), entry(10, 11), entry(11.5, 13)], now: nil)
        XCTAssertEqual(kinds(rows), ["item", "item", "item"])
    }

    // MARK: Now

    func testTheClockSplitsTheGapItFallsInto() {
        let rows = DayTimelineLayout.rows(items: [entry(9, 10), planned(13, 14)], now: at(11))
        XCTAssertEqual(kinds(rows), ["item", "gap", "now", "free", "item"])
        XCTAssertEqual(rows[1].minutes, 60, accuracy: 0.01)
        XCTAssertEqual(rows[3].minutes, 120, accuracy: 0.01)
    }

    func testTheClockSitsAfterTheLastSessionWhenNothingIsPlanned() {
        let rows = DayTimelineLayout.rows(items: [entry(9, 10)], now: at(12))
        XCTAssertEqual(kinds(rows), ["item", "gap", "now"])
    }

    func testTheClockIsNotDrawnOnAnotherDay() {
        let rows = DayTimelineLayout.rows(items: [entry(9, 10), entry(12, 13)], now: nil)
        XCTAssertFalse(kinds(rows).contains("now"))
    }

    func testARunningSessionStandsInForTheClock() {
        let session = Session(typeId: "focus", mode: .focus, durationSeconds: 3600)
        let rows = DayTimelineLayout.rows(items: [entry(9, 10), .active(session)], now: Date())
        XCTAssertFalse(kinds(rows).contains("now"))
    }

    // MARK: The band

    func testTheVisibleStretchIsReadOffTheRowsAtTheViewportsEdges() {
        // Two rows: 9–10 drawn from y -50 to 50, 10–12 from y 50 to 250.
        let frames = [
            DayRowFrame(minY: -50, maxY: 50, startMinute: 540, endMinute: 600),
            DayRowFrame(minY: 50, maxY: 250, startMinute: 600, endMinute: 720),
        ]
        let shown = DayTimelineLayout.visibleMinutes(frames: frames, viewportHeight: 150)
        XCTAssertEqual(shown?.lowerBound ?? 0, 570, accuracy: 0.01, "halfway through the first row")
        XCTAssertEqual(shown?.upperBound ?? 0, 660, accuracy: 0.01, "halfway through the second")
    }

    func testRowsOutOfViewDoNotCount() {
        let frames = [
            DayRowFrame(minY: -300, maxY: -200, startMinute: 300, endMinute: 360),
            DayRowFrame(minY: 0, maxY: 100, startMinute: 540, endMinute: 600),
            DayRowFrame(minY: 900, maxY: 1000, startMinute: 900, endMinute: 960),
        ]
        let shown = DayTimelineLayout.visibleMinutes(frames: frames, viewportHeight: 500)
        XCTAssertEqual(shown, 540...600)
    }

    func testNoBandWhileEveryRowIsInView() {
        let frames = [
            DayRowFrame(minY: 0, maxY: 100, startMinute: 540, endMinute: 600),
            DayRowFrame(minY: 103, maxY: 400, startMinute: 600, endMinute: 720),
        ]
        XCTAssertNil(DayTimelineLayout.band(frames: frames, viewportHeight: 500))
    }

    func testABandOnceARowIsScrolledOutOfView() {
        let frames = [
            DayRowFrame(minY: 0, maxY: 100, startMinute: 540, endMinute: 600),
            DayRowFrame(minY: 103, maxY: 600, startMinute: 600, endMinute: 720),
        ]
        XCTAssertNotNil(DayTimelineLayout.band(frames: frames, viewportHeight: 500))
    }

    func testNothingInViewMeansNoBand() {
        let frames = [DayRowFrame(minY: 600, maxY: 700, startMinute: 540, endMinute: 600)]
        XCTAssertNil(DayTimelineLayout.visibleMinutes(frames: frames, viewportHeight: 500))
    }

    // MARK: Notes

    func testTheNotesTabListsTheNightFirstThenEachNoteInOrderAndSkipsTheBlank() {
        func note(_ from: Double, _ to: Double, _ text: String, isNote: Bool = false) -> SessionEntry {
            var entry = SessionEntry(id: UUID(), category: "focus", durationSeconds: (to - from) * 3600,
                                     startDate: at(from), endDate: at(to), isNote: isNote)
            entry.reflection = SessionReflection(notes: text)
            return entry
        }
        let later = note(14, 15, "Afternoon slump")
        let earlier = note(9, 10, "Good start")
        let blank = note(11, 12, "   ")
        let alone = note(12.5, 12.5, "Idea for the planner", isNote: true)

        let notes = DayNote.notes(entries: [later, earlier, blank, alone],
                                  sleepNotes: " Slept badly ", wake: at(6.5))

        XCTAssertEqual(notes.map(\.text),
                       ["Slept badly", "Good start", "Idea for the planner", "Afternoon slump"])
    }

    func testNoNotesWhenNothingWasWritten() {
        XCTAssertTrue(DayNote.notes(entries: [], sleepNotes: "", wake: nil).isEmpty)
    }
}

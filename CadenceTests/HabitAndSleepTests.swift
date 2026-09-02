import SwiftUI
import XCTest
@testable import Cadence

final class DayTimelineTests: XCTestCase {

    private func date(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date())!
    }

    func testBlockFilledWhenMajorityCovered() {
        // 9:00–9:45 focus: blocks 108..116 fully covered, block 117 empty.
        let entry = SessionEntry(id: UUID(), category: "focus", durationSeconds: 45 * 60,
                                 startDate: date(9, 0), endDate: date(9, 45))
        let blocks = DayTimeline.blockTypes(for: Date(), log: [entry], activeSession: nil, now: date(12, 0))
        XCTAssertEqual(blocks[108], "focus") // 9:00–9:05
        XCTAssertEqual(blocks[116], "focus") // 9:40–9:45
        XCTAssertNil(blocks[117])            // 9:45–9:50
        XCTAssertNil(blocks[107])            // 8:55–9:00
    }

    func testBlockNotFilledAtExactlyHalf() {
        // 9:00–9:02:30 covers exactly half of block 108 — majority means more than half.
        let entry = SessionEntry(id: UUID(), category: "focus", durationSeconds: 150,
                                 startDate: date(9, 0), endDate: date(9, 0).addingTimeInterval(150))
        let blocks = DayTimeline.blockTypes(for: Date(), log: [entry], activeSession: nil, now: date(12, 0))
        XCTAssertNil(blocks[108])
    }

    func testMajorityTypeWinsBlock() {
        // Break covers 4 of the block's 5 minutes, focus 1 — break wins.
        let focus = SessionEntry(id: UUID(), category: "focus", durationSeconds: 60,
                                 startDate: date(9, 0), endDate: date(9, 1))
        let brk = SessionEntry(id: UUID(), category: "break", durationSeconds: 240,
                               startDate: date(9, 1), endDate: date(9, 5))
        let blocks = DayTimeline.blockTypes(for: Date(), log: [focus, brk], activeSession: nil, now: date(12, 0))
        XCTAssertEqual(blocks[108], "break")
    }

    func testActiveSessionPaintsBlocks() {
        let blocks = DayTimeline.blockTypes(
            for: Date(), log: [],
            activeSession: ("move", date(10, 0)),
            now: date(10, 12)
        )
        XCTAssertEqual(blocks[120], "move") // 10:00–10:05
        XCTAssertEqual(blocks[121], "move") // 10:05–10:10
        XCTAssertNil(blocks[122])           // 10:10–10:15 only 2 of 5 min covered
    }

    func testSleepFillsEmptyBlocks() {
        // Asleep midnight → 7:00am: blocks 0..83 sleep, 84 empty.
        let blocks = DayTimeline.blockTypes(
            for: Date(), log: [], activeSession: nil,
            sleepIntervals: [(0, 420)], now: date(12, 0)
        )
        XCTAssertEqual(blocks[0], DayTimeline.sleepTypeId)
        XCTAssertEqual(blocks[83], DayTimeline.sleepTypeId) // 6:55–7:00
        XCTAssertNil(blocks[84])                            // 7:00–7:05
    }

    func testProjectedBlocksCoverRemainingPlannedTime() {
        // At 10:00, a session running until 10:45 projects blocks 121..129
        // (10:05 onward); the 10:00–10:05 block is "now" and not yet projected.
        let actual = [String?](repeating: nil, count: DayTimeline.blocksPerDay)
        let projected = DayTimeline.projectedBlocks(
            for: Date(),
            session: ("focus", date(10, 45)),
            actual: actual,
            now: date(10, 0)
        )
        XCTAssertEqual(projected[121], "focus") // 10:05–10:10
        XCTAssertEqual(projected[128], "focus") // 10:40–10:45
        XCTAssertNil(projected[129])            // 10:45–10:50 past the end
    }

    func testProjectedBlocksSkipAlreadyFilledBlocks() {
        var actual = [String?](repeating: nil, count: DayTimeline.blocksPerDay)
        actual[123] = "focus" // already elapsed/solid
        let projected = DayTimeline.projectedBlocks(
            for: Date(),
            session: ("focus", date(10, 45)),
            actual: actual,
            now: date(10, 0)
        )
        XCTAssertNil(projected[123]) // not re-projected over a solid block
        XCTAssertEqual(projected[124], "focus")
    }

    func testNoProjectionOncePastEnd() {
        let actual = [String?](repeating: nil, count: DayTimeline.blocksPerDay)
        let projected = DayTimeline.projectedBlocks(
            for: Date(),
            session: ("focus", date(10, 0)),
            actual: actual,
            now: date(10, 30) // already in overtime
        )
        XCTAssertTrue(projected.allSatisfy { $0 == nil })
    }

    func testCalendarPreviewMarksUpcomingEvent() {
        // 2:00–3:00pm meeting seen from midday: blocks 168..179, icon on 168.
        let empty = [String?](repeating: nil, count: DayTimeline.blocksPerDay)
        let preview = DayTimeline.calendarPreview(
            for: Date(),
            events: [(date(14, 0), date(15, 0))],
            actual: empty,
            now: date(12, 0)
        )
        XCTAssertTrue(preview.blocks[168])   // 2:00–2:05
        XCTAssertTrue(preview.blocks[179])   // 2:55–3:00
        XCTAssertFalse(preview.blocks[180])  // 3:00–3:05
        XCTAssertEqual(preview.iconBlocks, [168])
    }

    func testCalendarPreviewDropsPastEvent() {
        let empty = [String?](repeating: nil, count: DayTimeline.blocksPerDay)
        let preview = DayTimeline.calendarPreview(
            for: Date(),
            events: [(date(9, 0), date(10, 0))],
            actual: empty,
            now: date(12, 0)
        )
        XCTAssertEqual(preview, .empty)
    }

    func testCalendarPreviewClearsOnlyTheBlocksASessionCovered() {
        var actual = [String?](repeating: nil, count: DayTimeline.blocksPerDay)
        for index in 170..<173 { actual[index] = "meeting" } // 2:10–2:25 of a 2:00–3:00 window
        let preview = DayTimeline.calendarPreview(
            for: Date(),
            events: [(date(14, 0), date(15, 0))],
            actual: actual,
            now: date(12, 0)
        )
        XCTAssertTrue(preview.blocks[169])   // 2:05–2:10 still previewed
        XCTAssertFalse(preview.blocks[170])  // covered by the session
        XCTAssertFalse(preview.blocks[172])
        XCTAssertTrue(preview.blocks[173])   // 2:25–2:30 back to the preview
        // Both surviving fragments are badged.
        XCTAssertEqual(preview.iconBlocks, [168, 173])
    }

    func testCalendarPreviewKeepsPlaceholderOverSleep() {
        // Sleep fill isn't a session choice, so it doesn't clear a meeting.
        var actual = [String?](repeating: nil, count: DayTimeline.blocksPerDay)
        actual[170] = DayTimeline.sleepTypeId
        let preview = DayTimeline.calendarPreview(
            for: Date(),
            events: [(date(14, 0), date(15, 0))],
            actual: actual,
            now: date(12, 0)
        )
        XCTAssertTrue(preview.blocks[170])
        XCTAssertEqual(preview.iconBlocks, [168])
    }

    func testCalendarPreviewOnlyDrawsRemainderOfEventInProgress() {
        // Half past a 2:00–3:00 meeting: only 2:30 onward is still ahead.
        let empty = [String?](repeating: nil, count: DayTimeline.blocksPerDay)
        let preview = DayTimeline.calendarPreview(
            for: Date(),
            events: [(date(14, 0), date(15, 0))],
            actual: empty,
            now: date(14, 30)
        )
        XCTAssertFalse(preview.blocks[173]) // 2:25–2:30 already gone
        XCTAssertTrue(preview.blocks[174])  // 2:30–2:35
        XCTAssertEqual(preview.iconBlocks, [174])
    }

    func testCalendarPreviewYieldsToProjectedSession() {
        let empty = [String?](repeating: nil, count: DayTimeline.blocksPerDay)
        var projected = [String?](repeating: nil, count: DayTimeline.blocksPerDay)
        for index in 168..<172 { projected[index] = "focus" }
        let preview = DayTimeline.calendarPreview(
            for: Date(),
            events: [(date(14, 0), date(15, 0))],
            actual: empty,
            projected: projected,
            now: date(12, 0)
        )
        XCTAssertFalse(preview.blocks[168])
        XCTAssertTrue(preview.blocks[172])
        XCTAssertEqual(preview.iconBlocks, [172]) // icon moves to the first drawn block
    }

    func testCalendarPreviewDropsPastBlocksOfAnEventItAlsoWorkedThrough() {
        // A 2:00–3:00 meeting, seen at 2:40, with a session logged 2:40–2:50:
        // everything before now is gone and the worked blocks stay coloured,
        // leaving only the 2:50–3:00 tail.
        var actual = [String?](repeating: nil, count: DayTimeline.blocksPerDay)
        for index in 176..<178 { actual[index] = "focus" }
        let preview = DayTimeline.calendarPreview(
            for: Date(),
            events: [(date(14, 0), date(15, 0))],
            actual: actual,
            now: date(14, 40)
        )
        XCTAssertFalse(preview.blocks[175]) // 2:35–2:40, past
        XCTAssertFalse(preview.blocks[176]) // worked
        XCTAssertTrue(preview.blocks[178])  // 2:50–2:55
        XCTAssertTrue(preview.blocks[179])  // 2:55–3:00
        XCTAssertEqual(preview.iconBlocks, [178])
    }

    func testSessionWinsBlockOverSleep() {
        // A logged session inside the sleep window keeps its blocks.
        let entry = SessionEntry(id: UUID(), category: "focus", durationSeconds: 10 * 60,
                                 startDate: date(6, 0), endDate: date(6, 10))
        let blocks = DayTimeline.blockTypes(
            for: Date(), log: [entry], activeSession: nil,
            sleepIntervals: [(0, 420)], now: date(12, 0)
        )
        XCTAssertEqual(blocks[72], "focus") // 6:00–6:05
        XCTAssertEqual(blocks[74], DayTimeline.sleepTypeId) // 6:10–6:15 back to sleep fill
    }
}

final class WeekTimelineTests: XCTestCase {

    func testSegmentsMergeConsecutiveRuns() {
        var blocks = [String?](repeating: nil, count: DayTimeline.blocksPerDay)
        for index in 0..<84 { blocks[index] = DayTimeline.sleepTypeId }
        for index in 108..<117 { blocks[index] = "focus" }
        for index in 117..<120 { blocks[index] = "break" }
        let segments = DayTimeline.segments(from: blocks)
        XCTAssertEqual(segments, [
            DayTimeline.TimelineSegment(typeId: DayTimeline.sleepTypeId, start: 0, length: 84),
            DayTimeline.TimelineSegment(typeId: "focus", start: 108, length: 9),
            DayTimeline.TimelineSegment(typeId: "break", start: 117, length: 3),
        ])
    }

    func testSegmentsEmptyWhenNoBlocks() {
        let blocks = [String?](repeating: nil, count: DayTimeline.blocksPerDay)
        XCTAssertTrue(DayTimeline.segments(from: blocks).isEmpty)
    }

    func testNightDurationSpansMidnight() {
        // Bed 9:30pm (-150) → wake 7:00am (420) = 9.5h.
        let entry = SleepEntry(dateKey: "2026-08-22", bedMinutes: -150, wakeMinutes: 420)
        XCTAssertEqual(entry.nightDurationMinutes, 570)
    }

    func testNightDurationNilWithoutBothEnds() {
        XCTAssertNil(SleepEntry(dateKey: "2026-08-22", bedMinutes: nil, wakeMinutes: 420).nightDurationMinutes)
        XCTAssertNil(SleepEntry(dateKey: "2026-08-22", bedMinutes: -150, wakeMinutes: nil).nightDurationMinutes)
    }
}

/// The Day page's two columns: how fine the hour grid draws, and how much
/// room it leaves the list beside it.
final class DayLayoutTests: XCTestCase {

    /// A phone gets quarter hours; a window with room for the finer grain and
    /// a readable list gets five-minute slices.
    func testGrainFollowsTheRoomLeftForTheList() {
        XCTAssertEqual(DayLayout.cells(pageWidth: 393), DayLayout.coarseCells)
        XCTAssertEqual(DayLayout.cells(pageWidth: 1000), DayLayout.fineCells)
    }

    /// The switch happens exactly where the list stops having its minimum.
    func testGrainSwitchesAtTheListMinimum() {
        let threshold = DayLayout.timelineColumnWidth(cells: DayLayout.fineCells)
            + DayLayout.minListWidth
        XCTAssertEqual(DayLayout.cells(pageWidth: threshold), DayLayout.fineCells)
        XCTAssertEqual(DayLayout.cells(pageWidth: threshold - 1), DayLayout.coarseCells)
    }

    /// Every streak chip takes the width of the longest figure in the list, so
    /// the checkboxes beside them stay in one column.
    func testStreakChipsShareTheWidestWidth() {
        // One digit: the chip stays the square the checkbox is.
        XCTAssertEqual(DayLayout.streakWidth(streaks: [0, 4, 9]), DayLayout.habitBoxSize)
        // One two-digit run widens the whole column, not just its own row.
        let twoDigits = DayLayout.streakWidth(streaks: [4, 19, 3])
        XCTAssertGreaterThan(twoDigits, DayLayout.habitBoxSize)
        XCTAssertEqual(DayLayout.streakWidth(streaks: [19, 19]), twoDigits)
        XCTAssertGreaterThan(DayLayout.streakWidth(streaks: [400]), twoDigits)
        // No habits, no figures to size against.
        XCTAssertEqual(DayLayout.streakWidth(streaks: []), DayLayout.habitBoxSize)
    }

    /// The rows grow into a tall page and shrink to fit a short one, and all
    /// 24 hours fit either way — the column doesn't scroll.
    func testRowsFitThePageHeight() {
        let tall = DayLayout.cellHeight(viewportHeight: 2000)
        XCTAssertEqual(tall, DayLayout.maxCellHeight)
        let short = DayLayout.cellHeight(viewportHeight: 420)
        XCTAssertLessThan(short, DayLayout.maxCellHeight)
        XCTAssertLessThanOrEqual(24 * short + 23 * DayLayout.cellGap + 2 * DayLayout.gutter, 420)
        // Never past the floor, however little room there is.
        XCTAssertEqual(DayLayout.cellHeight(viewportHeight: 100), DayLayout.minCellHeight)
    }

    /// The list takes what the timeline column leaves, up to its cap: a wide
    /// window centres the rows in the leftover room rather than stretching
    /// them, and the timeline column stays put on the left either way.
    func testListStopsGrowingAtItsCap() {
        let cells = DayLayout.fineCells
        let column = DayLayout.timelineColumnWidth(cells: cells)
        XCTAssertEqual(DayLayout.listWidth(pageWidth: 2000, cells: cells), DayLayout.maxListWidth)
        XCTAssertEqual(DayLayout.listWidth(pageWidth: column + 500, cells: cells), 500)
        // Never negative, however narrow the page.
        XCTAssertEqual(DayLayout.listWidth(pageWidth: 100, cells: cells), 0)
    }
}

final class DayGridLayoutTests: XCTestCase {

    func testWideWindowCapsAtStandardCell() {
        XCTAssertEqual(DayGridLayout.matchingCell(pageWidth: 1700), DayGridLayout.standardCell)
    }

    func testNarrowWindowShrinksBelowStandard() {
        let matched = DayGridLayout.matchingCell(pageWidth: 400)
        XCTAssertLessThan(matched, DayGridLayout.standardCell)
        XCTAssertEqual(matched, DayGridLayout.widthCell(totalWidth: 400), accuracy: 0.01)
    }
}

final class SleepProjectionTests: XCTestCase {

    private var store: SleepStore!

    override func setUp() {
        super.setUp()
        store = SleepStore(persisted: false)
    }

    private func key(daysAgo: Int) -> String {
        let day = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())!
        return DayRows.key(for: day)
    }

    func testMorningFillFromOwnEntry() {
        // Bed 9:30pm yesterday, wake 7:00am → today sleeps 12:00am–7:00am.
        store.setEntry(SleepEntry(dateKey: key(daysAgo: 0), bedMinutes: -150, wakeMinutes: 420))
        XCTAssertEqual(store.intervals(forDayKey: key(daysAgo: 0)).first?.startMinute, 0)
        XCTAssertEqual(store.intervals(forDayKey: key(daysAgo: 0)).first?.endMinute, 420)
    }

    func testEveningFilledRetroactivelyByNextDaysEntry() {
        // Today's entry (bed 9:30pm) paints yesterday 9:30pm–midnight.
        store.setEntry(SleepEntry(dateKey: key(daysAgo: 0), bedMinutes: -150, wakeMinutes: 420))
        let yesterday = store.intervals(forDayKey: key(daysAgo: 1))
        XCTAssertEqual(yesterday.count, 1)
        XCTAssertEqual(yesterday[0].startMinute, 1290) // 9:30pm
        XCTAssertEqual(yesterday[0].endMinute, 1440)
    }

    func testTodaysEveningStaysEmptyUntilTomorrow() {
        store.setEntry(SleepEntry(dateKey: key(daysAgo: 0), bedMinutes: -150, wakeMinutes: 420))
        let today = store.intervals(forDayKey: key(daysAgo: 0))
        XCTAssertEqual(today.count, 1)
        XCTAssertLessThanOrEqual(today[0].endMinute, 420) // nothing after wake
    }

    func testAfterMidnightBedStaysWithinOneDay() {
        // Bed 12:30am, wake 8:00am — all inside the wake day; nothing the day before.
        store.setEntry(SleepEntry(dateKey: key(daysAgo: 0), bedMinutes: 30, wakeMinutes: 480))
        let today = store.intervals(forDayKey: key(daysAgo: 0))
        XCTAssertEqual(today.count, 1)
        XCTAssertEqual(today[0].startMinute, 30)
        XCTAssertEqual(today[0].endMinute, 480)
        XCTAssertTrue(store.intervals(forDayKey: key(daysAgo: 1)).isEmpty)
    }

    func testMinutesSumsIntervals() {
        // 7h morning + 2.5h evening (from tomorrow's entry) = 570 min.
        store.setEntry(SleepEntry(dateKey: key(daysAgo: 0), bedMinutes: -150, wakeMinutes: 420))
        store.setEntry(SleepEntry(dateKey: key(daysAgo: -1), bedMinutes: -150, wakeMinutes: 400))
        XCTAssertEqual(store.minutes(forDayKey: key(daysAgo: 0)), 420 + 150)
    }

    /// Tomorrow's entry (bed 10:30pm) hands yesterday its bedtime row —
    /// as day-minutes of the day it closes, naming the entry it came from.
    func testRetroBedtimeComesFromNextDaysEntry() {
        store.setEntry(SleepEntry(dateKey: key(daysAgo: 0), bedMinutes: -90, wakeMinutes: 450))
        let retro = store.retroBedtime(forDayKey: key(daysAgo: 1))
        XCTAssertEqual(retro?.minutes, 24 * 60 - 90) // 10:30pm
        XCTAssertEqual(retro?.entryDayKey, key(daysAgo: 0))
    }

    func testNoRetroBedtimeUntilNextMorningLogged() {
        store.setEntry(SleepEntry(dateKey: key(daysAgo: 0), bedMinutes: -90, wakeMinutes: 450))
        XCTAssertNil(store.retroBedtime(forDayKey: key(daysAgo: 0)))
    }

    func testAfterMidnightBedLeavesNoRetroBedtime() {
        // Bed 12:30am belongs wholly to the wake day — nothing credited back.
        store.setEntry(SleepEntry(dateKey: key(daysAgo: 0), bedMinutes: 30, wakeMinutes: 480))
        XCTAssertNil(store.retroBedtime(forDayKey: key(daysAgo: 1)))
    }
}

final class HabitStreakTests: XCTestCase {

    private var store: HabitStore!

    override func setUp() {
        super.setUp()
        store = HabitStore(persisted: false)
    }

    private func key(daysAgo: Int) -> String {
        let day = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())!
        return DayRows.key(for: day)
    }

    func testStreakCountsConsecutiveDays() {
        store.add(name: "Steps")
        let id = store.habits[0].id
        store.setCompleted(true, habitId: id, on: key(daysAgo: 0))
        store.setCompleted(true, habitId: id, on: key(daysAgo: 1))
        store.setCompleted(true, habitId: id, on: key(daysAgo: 2))
        XCTAssertEqual(store.streak(for: id), 3)
    }

    func testStreakBrokenByGap() {
        store.add(name: "Steps")
        let id = store.habits[0].id
        store.setCompleted(true, habitId: id, on: key(daysAgo: 0))
        store.setCompleted(true, habitId: id, on: key(daysAgo: 2))
        XCTAssertEqual(store.streak(for: id), 1)
    }

    func testTodayIncompleteDoesNotBreakStreak() {
        store.add(name: "Steps")
        let id = store.habits[0].id
        store.setCompleted(true, habitId: id, on: key(daysAgo: 1))
        store.setCompleted(true, habitId: id, on: key(daysAgo: 2))
        XCTAssertEqual(store.streak(for: id), 2)
    }

    func testNoCompletionsMeansZeroStreak() {
        store.add(name: "Steps")
        XCTAssertEqual(store.streak(for: store.habits[0].id), 0)
    }

    private var orderedNames: [String] {
        store.habits.sorted { $0.sortOrder < $1.sortOrder }.map(\.name)
    }

    func testAddAfterInsertsBelowTarget() {
        store.add(name: "A")
        let aId = store.habits[0].id
        store.add(name: "C")
        let newId = store.add(name: "B", after: aId)
        XCTAssertEqual(orderedNames, ["A", "B", "C"])
        XCTAssertEqual(store.habits.first { $0.id == newId }?.name, "B")
    }

    func testAddWithoutTargetAppendsAtEnd() {
        store.add(name: "A")
        store.add(name: "B")
        XCTAssertEqual(orderedNames, ["A", "B"])
    }

    func testMoveReordersAndRenumbers() {
        store.add(name: "A")
        store.add(name: "B")
        store.add(name: "C")
        let cId = store.habits.first { $0.name == "C" }!.id
        let aId = store.habits.first { $0.name == "A" }!.id
        store.move(id: cId, to: aId)
        XCTAssertEqual(orderedNames, ["C", "A", "B"])
        XCTAssertEqual(store.habits.sorted { $0.sortOrder < $1.sortOrder }.map(\.sortOrder), [0, 1, 2])
    }
}

final class SleepEntryTests: XCTestCase {

    func testBedSlotMapping() {
        // 15-minute slots in the 8:00pm–3:00am window:
        // 8:00pm = slot 0, 9:30pm = slot 6, 2:45am = the last slot.
        XCTAssertEqual(SleepEntry(dateKey: "2026-08-21", bedMinutes: -240, wakeMinutes: nil).bedSlot, 0)
        XCTAssertEqual(SleepEntry(dateKey: "2026-08-21", bedMinutes: -150, wakeMinutes: nil).bedSlot, 6)
        XCTAssertEqual(SleepEntry(dateKey: "2026-08-21", bedMinutes: 165, wakeMinutes: nil).bedSlot,
                       SleepEntry.slots(in: SleepEntry.nightWindow) - 1)
    }

    func testWakeSlotMapping() {
        // 3:00am–noon window: 3:00am = slot 0, 7:00am = slot 16, 11:45am last.
        XCTAssertEqual(SleepEntry(dateKey: "2026-08-21", bedMinutes: nil, wakeMinutes: 180).wakeSlot, 0)
        XCTAssertEqual(SleepEntry(dateKey: "2026-08-21", bedMinutes: nil, wakeMinutes: 420).wakeSlot, 16)
        XCTAssertEqual(SleepEntry(dateKey: "2026-08-21", bedMinutes: nil, wakeMinutes: 705).wakeSlot,
                       SleepEntry.slots(in: SleepEntry.morningWindow) - 1)
    }

    func testOutOfWindowTimesHaveNoSlot() {
        // 7:45pm is before the night window; 12:15pm past the morning one.
        XCTAssertNil(SleepEntry(dateKey: "2026-08-21", bedMinutes: -255, wakeMinutes: nil).bedSlot)
        XCTAssertNil(SleepEntry(dateKey: "2026-08-21", bedMinutes: nil, wakeMinutes: 735).wakeSlot)
    }

    func testWindowSlotCounts() {
        // 7 hours of night, 9 of morning, four cells to the hour.
        XCTAssertEqual(SleepEntry.slots(in: SleepEntry.nightWindow), 28)
        XCTAssertEqual(SleepEntry.slots(in: SleepEntry.morningWindow), 36)
    }

    /// A night saved before symptoms and notes existed still decodes — a
    /// missing key is "nothing noted", not a lost night.
    func testSleepEntryDecodesWithoutNewFields() throws {
        let json = #"{"dateKey":"2026-08-21","bedMinutes":-150,"wakeMinutes":420}"#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(SleepEntry.self, from: json)
        XCTAssertTrue(decoded.symptoms.isEmpty)
        XCTAssertEqual(decoded.notes, "")
        XCTAssertEqual(decoded.bedMinutes, -150)
    }

    /// A night with only symptoms or thoughts is still a night worth keeping;
    /// only a fully blank one reads as a delete.
    func testSleepEntryEmptinessCoversAllFields() {
        XCTAssertTrue(SleepEntry(dateKey: "2026-08-21", bedMinutes: nil, wakeMinutes: nil).isEmpty)
        XCTAssertFalse(SleepEntry(dateKey: "2026-08-21", bedMinutes: nil, wakeMinutes: nil,
                                  symptoms: ["Restless"]).isEmpty)
        XCTAssertFalse(SleepEntry(dateKey: "2026-08-21", bedMinutes: nil, wakeMinutes: nil,
                                  notes: "rough night").isEmpty)
    }

    /// Typing a known option in any case files that option; anything new is
    /// Capitalized to match the built-ins.
    func testSearchFieldNormalizesTypedEntries() {
        XCTAssertEqual(MultiSelectSearchField.normalized("tired", options: ["Tired"]), "Tired")
        XCTAssertEqual(MultiSelectSearchField.normalized("stomach ache", options: ["Tired"]),
                       "Stomach Ache")
    }

    /// A word taught to one field suggests itself there forever after — and
    /// never twice.
    func testCustomOptionsPersistAndDeduplicate() {
        let field = "test.\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: "cadence.customOptions.\(field)") }
        CustomOptions.add("Oatmeal", for: field)
        CustomOptions.add("Oatmeal", for: field)
        CustomOptions.add("Banana Bread", for: field)
        XCTAssertEqual(CustomOptions.options(for: field), ["Banana Bread", "Oatmeal"])
    }

    func testClockLabel() {
        XCTAssertEqual(TimeFormatting.clockLabel(minutesFromMidnight: -150), "9:30pm")
        XCTAssertEqual(TimeFormatting.clockLabel(minutesFromMidnight: 420), "7:00am")
        XCTAssertEqual(TimeFormatting.clockLabel(minutesFromMidnight: 0), "12:00am")
        XCTAssertEqual(TimeFormatting.clockLabel(minutesFromMidnight: 750), "12:30pm")
    }
}

/// The active session must survive a quit: it's persisted as absolute dates so
/// remaining time is recomputed, not counted down from a stale number.
@MainActor
final class SessionPersistenceTests: XCTestCase {

    private let key = "cadence.activeSession"

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: key)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: key)
        super.tearDown()
    }

    private func makeState() -> AppState {
        AppState(statsStore: StatsStore(persisted: false),
                 habitStore: HabitStore(persisted: false),
                 sleepStore: SleepStore(persisted: false),
                 sessionTypeStore: SessionTypeStore(persisted: false))
    }

    private func persist(_ session: Session) {
        UserDefaults.standard.set(try! JSONEncoder().encode(session), forKey: key)
    }

    func testRunningSessionIsPersistedOnStart() {
        let state = makeState()
        state.selectedTypeId = "focus"
        state.selectPreset(45)
        state.startSession()
        XCTAssertNotNil(UserDefaults.standard.data(forKey: key))
    }

    func testEndingSessionClearsPersistedCopy() {
        let state = makeState()
        state.selectedTypeId = "focus"
        state.selectPreset(45)
        state.startSession()
        state.endSession()
        XCTAssertNil(UserDefaults.standard.data(forKey: key))
    }

    func testStillFutureSessionResumesLive() {
        // Started 10 min ago, 45 min long: resumes with ~35 min left.
        persist(Session(typeId: "focus", mode: .focus, totalDuration: 45 * 60,
                        startDate: Date().addingTimeInterval(-10 * 60),
                        targetEndDate: Date().addingTimeInterval(35 * 60)))
        let state = makeState()
        XCTAssertNotNil(state.activeSession)
        XCTAssertFalse(state.isInOvertime)
        XCTAssertEqual(state.activeSession!.remaining / 60, 35, accuracy: 1)
    }

    func testRecentlyExpiredSessionResumesInOvertime() {
        // Target passed 5 min ago — still within grace, so it keeps running.
        persist(Session(typeId: "focus", mode: .focus, totalDuration: 30 * 60,
                        startDate: Date().addingTimeInterval(-35 * 60),
                        targetEndDate: Date().addingTimeInterval(-5 * 60)))
        let state = makeState()
        XCTAssertNotNil(state.activeSession)
        XCTAssertTrue(state.isInOvertime)
    }

    func testLongExpiredSessionIsBankedNotResumed() {
        // Target passed 6 hours ago (machine asleep): record the planned time
        // and start clean rather than inventing 6 hours of overtime.
        persist(Session(typeId: "focus", mode: .focus, totalDuration: 30 * 60,
                        startDate: Date().addingTimeInterval(-6 * 3600 - 30 * 60),
                        targetEndDate: Date().addingTimeInterval(-6 * 3600)))
        let state = makeState()
        XCTAssertNil(state.activeSession)
        XCTAssertFalse(state.isInOvertime)
        XCTAssertEqual(state.statsStore.today.sessionLog.count, 1)
        // The banked duration is measured between two `Date()`s taken a beat
        // apart, so it lands a microsecond either side of the planned half hour.
        XCTAssertEqual(state.statsStore.today.sessionLog.first?.durationSeconds ?? 0,
                       30 * 60, accuracy: 0.01)
    }

    func testRestoredSessionKeepsItsOriginalStart() {
        let start = Date().addingTimeInterval(-20 * 60)
        persist(Session(typeId: "focus", mode: .focus, totalDuration: 45 * 60,
                        startDate: start, targetEndDate: start.addingTimeInterval(45 * 60)))
        let state = makeState()
        XCTAssertEqual(state.activeSession?.startDate.timeIntervalSince1970 ?? 0,
                       start.timeIntervalSince1970, accuracy: 0.5)
    }
}

/// The day cards' timelines, header model and chronological list.
@MainActor
final class DaySummaryCellTests: XCTestCase {

    /// The timeline's grain follows its width: 30-minute ticks at the
    /// narrowest, 15 with room, 5 with plenty — never letting a tick fall
    /// under 2pt with 2pt gaps, across the full 24-hour window.
    func testTimelineTickGrainFollowsWidth() {
        XCTAssertEqual(TimelineGrain.step(forWidth: 212), 30)
        XCTAssertEqual(TimelineGrain.step(forWidth: 400), 15)
        // 15-minute grain needs 96 ticks: 96 × 2pt + 95 × 2pt gaps.
        XCTAssertEqual(TimelineGrain.step(forWidth: 4 * 96 - 2), 15)
        XCTAssertEqual(TimelineGrain.step(forWidth: 4 * 96 - 3), 30)
        // The finest grain needs 288 ticks: 288 × 2pt + 287 × 2pt gaps.
        XCTAssertEqual(TimelineGrain.step(forWidth: 4 * 288 - 2), 5)
        XCTAssertEqual(TimelineGrain.step(forWidth: 4 * 288 - 3), 15)
    }

    /// The window spans the whole day, so clock minutes map straight onto it.
    func testTimelineWindowCoversFullDay() {
        XCTAssertEqual(TimelineGrain.windowStartMinutes, 0)
        XCTAssertEqual(TimelineGrain.windowEndMinutes, 24 * 60)
    }

    /// The wakeup files by its own timestamp, at the top of the morning —
    /// however late in the day the sleep entry was actually written — and the
    /// retroactive bedtime files down where the evening closed.
    func testNightEndsFileChronologically() {
        let cal = Calendar.current
        let nine = cal.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
        let session = SessionEntry(id: UUID(), category: "focus", durationSeconds: 3600,
                                   startDate: nine, endDate: nine.addingTimeInterval(3600))
        let wake = cal.date(bySettingHour: 7, minute: 30, second: 0, of: Date())!
        let bed = cal.date(bySettingHour: 22, minute: 30, second: 0, of: Date())!

        let items = DaySummary.dayItems(entries: [session], wake: wake, bed: bed)
        XCTAssertEqual(items.count, 3)
        if case .wakeup(let date) = items[0] {
            XCTAssertEqual(date, wake)
        } else {
            XCTFail("Wakeup should sort before the 9am session")
        }
        if case .bedtime(let date) = items[2] {
            XCTAssertEqual(date, bed)
        } else {
            XCTFail("Bedtime should sort after the 9am session")
        }

        // No sleep entries yet: neither synthesized row.
        XCTAssertEqual(DaySummary.dayItems(entries: [session], wake: nil).count, 1)
    }

    /// Coarse ticks take whichever value covers most of their blocks, so a
    /// short session still shows at the 30-minute grain; empty blocks don't
    /// outvote a real one.
    func testTickValuesTakePlurality() {
        var blocks = [String?](repeating: nil, count: 12)
        blocks[0] = "sleep"; blocks[1] = "sleep"; blocks[2] = "sleep"
        blocks[3] = "move" // 15 minutes inside an otherwise empty half hour
        blocks[6] = "focus"; blocks[7] = "focus"; blocks[8] = "break"
        let ticks = DayTimeline.tickValues(blocks: blocks, blocksPerTick: 6)
        XCTAssertEqual(ticks, ["sleep", "focus"])

        // A lone block still claims its tick; an all-empty tick stays nil.
        var sparse = [String?](repeating: nil, count: 12)
        sparse[7] = "move"
        XCTAssertEqual(DayTimeline.tickValues(blocks: sparse, blocksPerTick: 6), [nil, "move"])

        // The five-minute grain passes blocks straight through.
        XCTAssertEqual(DayTimeline.tickValues(blocks: sparse, blocksPerTick: 1), sparse)
    }

    /// The day's blocks, coloured: sleep in the sleep blue, nil where the day
    /// was awake and empty.
    func testBlockColorsPaintSleepAndLeaveGaps() {
        let sleep = SleepStore(persisted: false)
        let todayKey = DayRows.key(for: Date())
        sleep.setEntry(SleepEntry(dateKey: todayKey, bedMinutes: -60, wakeMinutes: 480)) // 9h
        let state = AppState(statsStore: StatsStore(persisted: false),
                             habitStore: HabitStore(persisted: false),
                             sleepStore: sleep, sessionTypeStore: SessionTypeStore(persisted: false))

        // isToday false so a persisted active session (AppState restores one
        // from UserDefaults) can't paint blocks into the assertion.
        let colors = DaySummary.blockColors(state: state, dayKey: todayKey, stats: nil,
                                            isToday: false, now: Date())
        XCTAssertEqual(colors.count, DayTimeline.blocksPerDay)
        XCTAssertEqual(colors[0], Theme.typeBlue)   // asleep at midnight
        XCTAssertNil(colors[100])                   // 8:20am, awake and empty
    }

    /// The Day grid draws one cell per slice of an hour: 96 quarter hours at
    /// the coarse grain, 288 five-minute slices at the fine one.
    func testGridColorsFollowTheGrain() {
        let sleep = SleepStore(persisted: false)
        let today = Calendar.current.startOfDay(for: Date())
        sleep.setEntry(SleepEntry(dateKey: DayRows.key(for: today), bedMinutes: -60, wakeMinutes: 480))
        let state = AppState(statsStore: StatsStore(persisted: false),
                             habitStore: HabitStore(persisted: false),
                             sleepStore: sleep, sessionTypeStore: SessionTypeStore(persisted: false))

        let coarse = DaySummary.gridColors(state: state, day: today, stats: nil, isToday: false,
                                           cellsPerHour: DayLayout.coarseCells, now: Date())
        let fine = DaySummary.gridColors(state: state, day: today, stats: nil, isToday: false,
                                         cellsPerHour: DayLayout.fineCells, now: Date())
        XCTAssertEqual(coarse.count, 24 * DayLayout.coarseCells)
        XCTAssertEqual(fine.count, 24 * DayLayout.fineCells)
        // Midnight is asleep at either grain.
        XCTAssertEqual(coarse[0], Theme.typeBlue)
        XCTAssertEqual(fine[0], Theme.typeBlue)
    }

    /// Each question answers on its own line, labeled — no dot-joined runs.
    func testAnswerLinesSplitPerQuestion() {
        var entry = SessionEntry.note(
            reflection: SessionReflection(
                mood: .low, feelings: ["Tired", "Stuck"],
                food: FoodLog(meal: "Lunch", ingredients: ["Rice"],
                              before: ["Hungry"], after: ["Tired"])
            ),
            at: Date()
        )
        XCTAssertEqual(DaySummary.answerLines(for: entry), [
            "Food: Rice",
            "Before: Hungry",
            "After: Tired",
            "Mood: Low",
            "Feelings: Tired, Stuck",
        ])
        entry.reflection = nil
        XCTAssertTrue(DaySummary.answerLines(for: entry).isEmpty)
    }

    func testCompactClockDropsSuffixButAlwaysWritesMinutes() {
        XCTAssertEqual(TimeFormatting.compactClock(minutesFromMidnight: 10 * 60), "10:00")
        XCTAssertEqual(TimeFormatting.compactClock(minutesFromMidnight: 7 * 60 + 30), "7:30")
        XCTAssertEqual(TimeFormatting.compactClock(minutesFromMidnight: 0), "12:00")
        XCTAssertEqual(TimeFormatting.compactClock(minutesFromMidnight: 23 * 60 + 15), "11:15")
    }

    func testSleepHoursLabel() {
        XCTAssertEqual(TimeFormatting.sleepHours(minutes: 9 * 60), "9hrs")
        XCTAssertEqual(TimeFormatting.sleepHours(minutes: 8 * 60 + 30), "8.5hrs")
    }
}

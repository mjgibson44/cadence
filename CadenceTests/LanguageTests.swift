import XCTest
@testable import Cadence

/// The code half of the language features — the half that has to be right.
/// The model reads a sentence into a draft; everything after that is here.
final class LanguageTests: XCTestCase {

    private func typeId(_ kind: DayDraft.Kind) -> String? {
        switch kind {
        case .workout: "move"
        case .meal: "needs"
        case .focus: "focus"
        case .rest: "break"
        case .other: nil
        }
    }

    func testTimesInTheWaysPeopleWriteThem() {
        XCTAssertEqual(DayDraft.minute("08:00"), 480)
        XCTAssertEqual(DayDraft.minute("8:00"), 480)
        XCTAssertEqual(DayDraft.minute("16:30"), 990)
        XCTAssertEqual(DayDraft.minute("4:30 pm"), 990)
        XCTAssertEqual(DayDraft.minute("9am"), 540)
        XCTAssertEqual(DayDraft.minute("12pm"), 720)
        XCTAssertEqual(DayDraft.minute("12am"), 0)
        XCTAssertNil(DayDraft.minute(""))
        XCTAssertNil(DayDraft.minute("lunchtime"))
        XCTAssertNil(DayDraft.minute("25:00"))
    }

    /// "I start at 8, work out around 11, lunch after, wrap up by 4:30."
    func testTheExampleDayBecomesTheList() {
        let draft = DayDraft(
            start: "08:00", end: "16:30",
            items: [
                .init(name: "Workout", kind: .workout, time: "11:00", followsPrevious: false, endsDay: false, minutes: 60),
                .init(name: "Lunch", kind: .meal, time: "", followsPrevious: true, endsDay: false, minutes: 45),
                .init(name: "Wrap up", kind: .focus, time: "", followsPrevious: false, endsDay: true, minutes: 15),
            ],
            standingDesk: true, unused: [])
        let (template, unused) = draft.applied(to: .defaults(for: .office), typeId: typeId)
        XCTAssertTrue(unused.isEmpty)
        XCTAssertEqual(template.startMinute, 480)
        XCTAssertEqual(template.endMinute, 990)
        XCTAssertTrue(template.sitStand)
        // Wrapping up by 4:30 is the day's end, not a session of its own.
        XCTAssertEqual(template.anchors.map(\.name), ["Workout", "Lunch"])
        XCTAssertEqual(template.anchors[0].timing, .at(minute: 660))
        XCTAssertEqual(template.anchors[1].timing, .after(anchorId: template.anchors[0].id))
    }

    /// Anything it can't hold is said back, never silently dropped.
    func testWhatDoesntFitIsSaidBack() {
        let draft = DayDraft(
            start: "", end: "",
            items: [
                .init(name: "Walk the dog", kind: .other, time: "15:00", followsPrevious: false, endsDay: false, minutes: 30),
                .init(name: "Gym", kind: .workout, time: "", followsPrevious: false, endsDay: false, minutes: 60),
            ],
            standingDesk: true, unused: ["no meetings on Fridays"])
        let base = DayTemplate.defaults(for: .home)
        let (template, unused) = draft.applied(to: base, typeId: typeId)
        XCTAssertEqual(template.anchors, base.anchors, "nothing usable, so the list stays as it was")
        XCTAssertEqual(template.startMinute, base.startMinute)
        XCTAssertEqual(unused, ["no meetings on Fridays", "Walk the dog", "Gym (no time given)"])
    }

    func testTheWeekIsCountedNotGuessed() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        func key(_ offset: Int) -> String { DayRows.key(for: calendar.date(byAdding: .day, value: -offset, to: today)!) }
        func at(_ offset: Int, _ hour: Int) -> Date {
            calendar.date(bySettingHour: hour, minute: 0, second: 0,
                          of: calendar.date(byAdding: .day, value: -offset, to: today)!)!
        }
        let contexts = [
            key(1): DayContext(dateKey: key(1), dayType: .home, startedAt: at(1, 8)),
            key(2): DayContext(dateKey: key(2), dayType: .office, startedAt: at(2, 9)),
            key(3): DayContext(dateKey: key(3), dayType: .home, isUnusual: true, startedAt: at(3, 9)),
            key(20): DayContext(dateKey: key(20), dayType: .home, startedAt: at(20, 8)),
        ]
        let workout = SessionEntry(id: UUID(), category: "move", durationSeconds: 3600,
                                   startDate: at(1, 11), endDate: at(1, 12))
        let focus = SessionEntry(id: UUID(), category: "focus", durationSeconds: 7200,
                                 startDate: at(1, 8), endDate: at(1, 10),
                                 reflection: SessionReflection(notes: "Great focus after the run."))
        let days = [DailyStats(date: key(1), sessionLog: [workout, focus])]
        let events = [
            PilotEvent(at: at(1, 9), kind: .sessionStarted(typeId: "break", plannedSeconds: 600, via: .autopilot,
                                                           suggestedTypeId: nil, suggestedSeconds: nil)),
            PilotEvent(at: at(1, 10), kind: .breakInterrupted),
        ]
        let digest = WeekDigest.make(days: days, contexts: contexts, events: events, focusTypeId: "focus",
                                     breakTypeId: "break", workoutTypeId: "move", today: Date())
        XCTAssertEqual(digest.facts.first, "Started 3 of the last 7 days: 1 home, 1 office, 1 different.")
        XCTAssertTrue(digest.facts.contains("Worked out on 1 day."))
        XCTAssertTrue(digest.facts.contains("Breaks: 1 taken, 1 skipped or typed through."))
        XCTAssertEqual(digest.notes, ["Great focus after the run."])
        XCTAssertTrue(digest.prompt.contains("Great focus after the run."))
    }
}

import XCTest
@testable import Cadence

final class EventClassifierTests: XCTestCase {

    private func kind(_ title: String, _ configure: (inout CalendarEventFacts) -> Void = { _ in })
        -> CalendarEventKind {
        var facts = CalendarEventFacts(title: title)
        configure(&facts)
        return EventClassifier.classify(facts)
    }

    // MARK: - Events that don't take your time

    func testDeclinedFreeAndCancelledEventsAreIgnored() {
        XCTAssertEqual(kind("Design review") { $0.myResponse = .declined; $0.otherPeople = 4 }, .ignored)
        XCTAssertEqual(kind("Company all-hands") { $0.isFree = true; $0.otherPeople = 90 }, .ignored)
        XCTAssertEqual(kind("Standup") { $0.isCanceled = true; $0.otherPeople = 5 }, .ignored)
    }

    func testIgnoredCalendarIsIgnoredWhateverTheEvent() {
        XCTAssertEqual(kind("Dentist") { $0.role = .ignore }, .ignored)
    }

    func testSharedCalendarOnlyCountsWhatYoureInvitedTo() {
        XCTAssertEqual(kind("Sam: Dentist") { $0.role = .shared }, .ignored)
        XCTAssertEqual(kind("Parent evening") { $0.role = .shared; $0.myResponse = .accepted; $0.otherPeople = 1 },
                       .appointment)
    }

    // MARK: - Meetings and holds

    func testCallLinkMakesAMeetingWhateverTheTitle() {
        XCTAssertEqual(kind("Lunch & learn") { $0.url = "https://zoom.us/j/123"; $0.otherPeople = 30 }, .meeting)
        XCTAssertEqual(kind("Catch up") { $0.role = .personal; $0.location = "Google Meet"; $0.otherPeople = 1 },
                       .meeting)
        XCTAssertEqual(kind("Sync") { $0.notes = "Join: https://teams.microsoft.com/l/meetup"; $0.otherPeople = 3 },
                       .meeting)
    }

    func testFocusHoldNeedsToBeYoursAlone() {
        XCTAssertEqual(kind("Focus time"), .focusHold)
        XCTAssertEqual(kind("Deep work: Q4 plan"), .focusHold)
        XCTAssertEqual(kind("Focus group") { $0.otherPeople = 12 }, .meeting)
    }

    func testSoloWorkEventIsTimeHeldForYourself() {
        XCTAssertEqual(kind("Write launch post"), .focusHold)
        XCTAssertEqual(kind("Planning") { $0.otherPeople = 3 }, .meeting)
    }

    func testBookedRoomIsAMeeting() {
        XCTAssertEqual(kind("Quarterly review") { $0.hasRoom = true; $0.hasPlace = true; $0.otherPeople = 6 },
                       .meeting)
    }

    // MARK: - Away, workouts and meals

    func testAppointmentsByTitle() {
        XCTAssertEqual(kind("Dentist"), .appointment)
        XCTAssertEqual(kind("Dr. Patel"), .appointment)
        XCTAssertEqual(kind("Haircut") { $0.role = .personal }, .appointment)
    }

    func testAPlaceYouHaveToGoToIsAnAppointment() {
        XCTAssertEqual(kind("Meet the architect") { $0.hasPlace = true; $0.otherPeople = 1 }, .appointment)
    }

    func testPersonalEventsDefaultToAway() {
        XCTAssertEqual(kind("Collect parcel") { $0.role = .personal }, .appointment)
    }

    func testTravel() {
        XCTAssertEqual(kind("Flight to Denver (UA 123)"), .travel)
        XCTAssertEqual(kind("Train to London") { $0.role = .personal }, .travel)
    }

    func testWorkoutsAndMeals() {
        XCTAssertEqual(kind("Gym"), .workout)
        XCTAssertEqual(kind("Morning run") { $0.role = .personal }, .workout)
        XCTAssertEqual(kind("Lunch with Sam") { $0.otherPeople = 1 }, .meal)
    }

    func testWordsMatchWholeWordsOnly() {
        // "run" is not in "Brunch"; "brunch" is its own meal.
        XCTAssertEqual(kind("Brunch") { $0.role = .personal }, .meal)
        XCTAssertEqual(kind("Rerun analysis") { $0.otherPeople = 2 }, .meeting)
    }

    func testWorkLookingLikeAWorkoutStaysWork() {
        XCTAssertEqual(kind("Dry run of the demo") { $0.otherPeople = 2 }, .meeting)
        XCTAssertEqual(kind("Team lunch") { $0.otherPeople = 14 }, .meeting)
    }

    // MARK: - Roles

    func testRoleGuesses() {
        XCTAssertEqual(CalendarRole.guess(for: CalendarInfo(title: "Birthdays", sourceTitle: "Other",
                                                            isBirthdays: true)), .ignore)
        XCTAssertEqual(CalendarRole.guess(for: CalendarInfo(title: "US Holidays", sourceTitle: "Subscribed",
                                                            isSubscription: true)), .ignore)
        XCTAssertEqual(CalendarRole.guess(for: CalendarInfo(title: "Calendar", sourceTitle: "Exchange",
                                                            isExchange: true)), .work)
        XCTAssertEqual(CalendarRole.guess(for: CalendarInfo(title: "me@acme.com", sourceTitle: "me@acme.com")),
                       .work)
        XCTAssertEqual(CalendarRole.guess(for: CalendarInfo(title: "me@gmail.com", sourceTitle: "me@gmail.com")),
                       .personal)
        XCTAssertEqual(CalendarRole.guess(for: CalendarInfo(title: "Home", sourceTitle: "iCloud", isICloud: true)),
                       .personal)
        XCTAssertEqual(CalendarRole.guess(for: CalendarInfo(title: "Sam Lee", sourceTitle: "me@acme.com",
                                                            isReadOnly: true)), .shared)
    }
}

extension EventClassifierTests {
    func testASkippedEventSaysWhy() {
        XCTAssertEqual(EventClassifier.whyIgnored(CalendarEventFacts(title: "OOO", role: .shared)),
                       "It’s on a shared calendar and you’re not invited.")
        XCTAssertEqual(EventClassifier.whyIgnored(CalendarEventFacts(title: "OOO", isFree: true)),
                       "It’s marked as free time.")
        XCTAssertNil(EventClassifier.whyIgnored(CalendarEventFacts(title: "OOO")))
    }

    /// Teaching beats the guesses — free time, someone else's calendar — but
    /// not your calendar's facts.
    func testTeachingCanBringASkippedEventIn() {
        var shared = CalendarEventFacts(title: "OOO", role: .shared)
        XCTAssertTrue(EventClassifier.isTeachable(shared))
        shared.taughtKind = .appointment
        XCTAssertEqual(EventClassifier.classify(shared), .appointment)

        var free = CalendarEventFacts(title: "Out of office", isFree: true)
        free.taughtKind = .appointment
        XCTAssertEqual(EventClassifier.classify(free), .appointment)

        var declined = CalendarEventFacts(title: "Planning", myResponse: .declined)
        XCTAssertFalse(EventClassifier.isTeachable(declined))
        declined.taughtKind = .meeting
        XCTAssertEqual(EventClassifier.classify(declined), .ignored)
    }
}

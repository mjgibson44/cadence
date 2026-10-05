import Foundation

/// What a calendar event means for the day. Every timed event used to be read
/// as a meeting — so "Dentist" was offered as a Meeting to run until it ended,
/// a "Focus time" hold warned you it was about to start, and an invitation
/// you'd declined still blocked the time.
enum CalendarEventKind: String, Codable, CaseIterable {
    /// At the desk: a call, or a meeting in a room.
    case meeting
    /// Somewhere else: the dentist, a haircut, picking someone up.
    case appointment
    /// A flight, a train, a drive somewhere.
    case travel
    case workout
    case meal
    /// Time held for your own work.
    case focusHold
    /// Declined, cancelled, marked free, or on a calendar you've said not to
    /// use, or someone else's that you aren't invited to. Doesn't block time.
    case ignored

    /// You won't be at the computer for it.
    var isAway: Bool { self == .appointment || self == .travel }

    var label: String {
        switch self {
        case .meeting: "Meeting"
        case .appointment: "Out"
        case .travel: "Travel"
        case .workout: "Workout"
        case .meal: "Meal"
        case .focusHold: "Focus time"
        case .ignored: "Ignore"
        }
    }
}

/// The parts of an `EKEvent` the classifier reads, lifted out so it can be
/// tested without an event store.
struct CalendarEventFacts: Equatable {
    enum Response: Equatable { case none, accepted, tentative, pending, declined }

    var title: String
    var location = ""
    var notes = ""
    var url = ""
    var role: CalendarRole = .work
    /// The location resolved to a real place — it has coordinates.
    var hasPlace = false
    var isFree = false
    var isCanceled = false
    /// Your own answer to the invitation; `.none` when you aren't on it.
    var myResponse: Response = .none
    /// People invited other than you. Rooms and resources aren't counted.
    var otherPeople = 0
    /// A meeting room is booked for it.
    var hasRoom = false
    /// What you've said events with this title are. Beats every rule below
    /// except the ones about whether the time is yours at all.
    var taughtKind: CalendarEventKind?
}

/// Works out what an event is from what its calendar is for, what EventKit
/// knows about it, and — last — its title. Deliberately plain rules: every
/// answer can be explained in a sentence, and a wrong one is fixable by
/// changing a calendar's role rather than by guessing at a model.
enum EventClassifier {

    static func classify(_ event: CalendarEventFacts) -> CalendarEventKind {
        if event.role == .ignore || event.isCanceled || event.myResponse == .declined {
            return .ignored
        }
        // What you've said beats the guesses below — including "it's marked
        // free" and "it's someone else's", both of which are wrong often
        // enough (an out-of-office block, a shared family appointment).
        if let taught = event.taughtKind { return taught }
        if event.isFree { return .ignored }
        // Someone else's calendar: only what you're invited to is yours.
        if event.role == .shared && event.myResponse == .none { return .ignored }

        let title = normalized(event.title)
        let alone = event.otherPeople == 0

        // Only a hold with nobody else on it — "Focus group" with twelve
        // people is a meeting.
        if alone && contains(title, focusPhrases) { return .focusHold }
        // A call is at the desk, whatever it's called.
        if hasCallLink(event) { return .meeting }
        if contains(title, travelPhrases) { return .travel }
        // A small group at most: "Lunch & learn" for forty is a meeting, and
        // so is the team's "dry run".
        if event.otherPeople <= 2 && contains(title, workoutPhrases)
            && !contains(title, notWorkoutPhrases) {
            return .workout
        }
        if event.otherPeople <= 2 && contains(title, mealPhrases) { return .meal }
        if contains(title, appointmentPhrases) { return .appointment }
        if event.hasRoom { return .meeting }
        // A real address that isn't a booked room: you have to go there.
        if event.hasPlace { return .appointment }

        switch event.role {
        case .personal, .shared:
            return .appointment
        case .work, .ignore:
            // Nobody else on it and no call: time you've blocked out for
            // yourself on the work calendar.
            return alone ? .focusHold : .meeting
        }
    }

    /// Why an event isn't in the plan, in words — so a skipped event is never
    /// a mystery. Nil when it isn't skipped.
    static func whyIgnored(_ event: CalendarEventFacts) -> String? {
        guard classify(event) == .ignored else { return nil }
        if event.role == .ignore { return "Its calendar is set to Don’t use." }
        if event.isCanceled { return "It was cancelled." }
        if event.myResponse == .declined { return "You declined it." }
        if event.taughtKind == .ignored { return "You said to ignore it." }
        if event.isFree { return "It’s marked as free time." }
        if event.role == .shared { return "It’s on a shared calendar and you’re not invited." }
        return nil
    }

    /// Teaching it a kind would bring it into the plan: not a decline, a
    /// cancellation, or a calendar switched off — those are your calendar's
    /// facts, not Cadence's guesses.
    static func isTeachable(_ event: CalendarEventFacts) -> Bool {
        event.role != .ignore && !event.isCanceled && event.myResponse != .declined
    }

    // MARK: - Titles

    /// What a taught answer is filed under: the title's words without any
    /// that are just numbers, so "Dentist 2pm" and "Dentist" share one, and so
    /// does every week's "Sprint 42 review".
    static func ruleKey(for title: String) -> String {
        normalized(title)
            .split(separator: " ")
            .filter { !$0.allSatisfy(\.isNumber) }
            .joined(separator: " ")
    }

    /// Lowercased, punctuation folded to spaces and padded, so a phrase
    /// matches whole words only — "run" is in "Morning run", not in "Brunch".
    static func normalized(_ text: String) -> String {
        let folded = text.lowercased().unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        let words = String(folded).split(separator: " ")
        return " " + words.joined(separator: " ") + " "
    }

    private static func contains(_ normalizedTitle: String, _ phrases: [String]) -> Bool {
        phrases.contains { normalizedTitle.contains(" \($0) ") }
    }

    private static let focusPhrases = [
        "focus", "focus time", "focus block", "deep work", "heads down",
        "no meetings", "do not book", "dnd", "maker time", "writing time",
    ]

    private static let travelPhrases = [
        "flight", "fly to", "flying", "airport", "layover", "boarding",
        "train to", "train from", "train home", "drive to", "commute", "travel",
    ]

    private static let workoutPhrases = [
        "gym", "workout", "work out", "run", "running", "jog", "climb", "climbing",
        "bouldering", "yoga", "pilates", "swim", "swimming", "cycling",
        "bike ride", "crossfit", "hiit", "tennis", "hike", "exercise",
    ]

    /// Work that borrows a workout's words.
    private static let notWorkoutPhrases = ["dry run", "run through", "run of show"]

    private static let mealPhrases = ["lunch", "breakfast", "brunch", "dinner"]

    private static let appointmentPhrases = [
        "dentist", "dental", "doctor", "dr", "gp", "appointment", "appt",
        "physio", "physiotherapy", "therapy", "therapist", "chiro",
        "chiropractor", "haircut", "hair", "barber", "vet", "optometrist",
        "optician", "eye exam", "checkup", "check up", "clinic", "hospital",
        "pharmacy", "dmv", "mechanic", "car service", "oil change", "ooo",
        "out of office", "pick up", "pickup", "drop off", "school run",
    ]

    // MARK: - Calls

    /// A meeting link anywhere the calendar apps put one.
    static func hasCallLink(_ event: CalendarEventFacts) -> Bool {
        let haystack = [event.url, event.location, event.notes]
            .joined(separator: " ")
            .lowercased()
        if callHosts.contains(where: haystack.contains) { return true }
        // Some apps write just the service's name into the location.
        let location = normalized(event.location)
        return contains(location, callNames)
    }

    private static let callHosts = [
        "zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com",
        "webex.com", "whereby.com", "around.co", "facetime.apple.com",
        "chime.aws", "gotomeeting.com", "meet.jit.si", "bluejeans.com", "tuple.app",
    ]

    private static let callNames = [
        "zoom", "google meet", "microsoft teams", "teams meeting", "facetime", "webex",
    ]
}

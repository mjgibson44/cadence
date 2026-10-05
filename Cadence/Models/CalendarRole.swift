import Foundation

/// What a calendar is *for*, which is the cheapest clue there is to what its
/// events mean. Replaces the old on/off switch per calendar: off is simply
/// `.ignore`.
enum CalendarRole: String, Codable, CaseIterable, Identifiable {
    /// Meetings, by default — at the desk, on a call or in a room.
    case work
    /// Things you leave for, by default: the dentist, a haircut.
    case personal
    /// Somebody else's calendar shared with you. Only what you're invited to
    /// is yours; the rest never blocks your time.
    case shared
    /// Not read at all: holidays, birthdays, fixtures.
    case ignore

    var id: String { rawValue }

    var label: String {
        switch self {
        case .work: "Work"
        case .personal: "Personal"
        case .shared: "Shared"
        case .ignore: "Don’t use"
        }
    }

    /// The best guess from what EventKit says about a calendar, so the list
    /// arrives pre-filled and setting it up is a glance rather than a chore.
    static func guess(for calendar: CalendarInfo) -> CalendarRole {
        if calendar.isBirthdays || calendar.isSubscription { return .ignore }
        let title = calendar.title.lowercased()
        if title.contains("holiday") || title.contains("birthday") { return .ignore }
        // Read-only and not a subscription: someone else's calendar that
        // you've been given sight of. Your own are always writable.
        if calendar.isReadOnly { return .shared }
        if calendar.isExchange { return .work }
        if calendar.isICloud || calendar.isLocal { return .personal }
        // A Google or CalDAV account is titled with its address, and a
        // company domain is as good a sign of work as there is.
        if let domain = calendar.sourceTitle.lowercased().split(separator: "@").last,
           calendar.sourceTitle.contains("@") {
            return personalDomains.contains(String(domain)) ? .personal : .work
        }
        return .personal
    }

    private static let personalDomains: Set<String> = [
        "gmail.com", "googlemail.com", "icloud.com", "me.com", "mac.com",
        "outlook.com", "hotmail.com", "live.com", "msn.com", "yahoo.com",
        "proton.me", "protonmail.com", "fastmail.com", "aol.com", "hey.com",
    ]
}

/// The few facts about an `EKCalendar` the role guess reads, lifted out so the
/// guess can be tested without an event store.
struct CalendarInfo: Equatable {
    var title: String
    /// The account it lives in — an email address for Google and most CalDAV.
    var sourceTitle: String
    var isReadOnly = false
    var isSubscription = false
    var isBirthdays = false
    var isExchange = false
    var isICloud = false
    var isLocal = false
}

#if os(macOS)
import Foundation

/// Guesses what kind of day today is, so the morning sheet can arrive with it
/// already chosen and a line saying why. You confirm it by starting the day,
/// or correct it with one tap — and the correction becomes the pattern the
/// next guess reads.
enum DayTypeInference {
    struct Guess: Equatable {
        var dayType: DayType
        /// Why, when there's more to it than "it's the default".
        var reason: String?
    }

    /// A day already started, and what it was.
    struct PastDay: Equatable {
        var date: Date
        var dayType: DayType
    }

    /// Strongest clue first: something on the calendar that says so, then
    /// the days you've given each kind of day, then what this weekday has
    /// been lately, then booked meeting rooms. Rooms are only a nudge — they
    /// get booked for hybrid meetings you join from home.
    ///
    /// `planned` is the kinds of day planned on today's weekday. When it's
    /// just one, that's the answer short of the calendar saying otherwise —
    /// you said so yourself.
    static func guess(allDayTitles: [String], meetings: Int, meetingsWithRoom: Int,
                      history: [PastDay], planned: [DayType] = DayType.allCases, today: Date,
                      calendar: Calendar = .current) -> Guess {
        for title in allDayTitles {
            let words = EventClassifier.normalized(title)
            // "Out of office" is leave, not the office.
            if leavePhrases.contains(where: { words.contains(" \($0) ") }) { continue }
            if officePhrases.contains(where: { words.contains(" \($0) ") }) {
                return Guess(dayType: .office, reason: "“\(title)” is on your calendar")
            }
            if homePhrases.contains(where: { words.contains(" \($0) ") }) {
                return Guess(dayType: .home, reason: "“\(title)” is on your calendar")
            }
        }

        if planned.count == 1, let only = planned.first {
            let name = today.formatted(.dateTime.weekday(.wide))
            return Guess(dayType: only, reason: "\(name)s are \(only.label.lowercased())s")
        }

        let weekday = calendar.component(.weekday, from: today)
        let recent = history
            .filter { calendar.component(.weekday, from: $0.date) == weekday
                && $0.date < calendar.startOfDay(for: today)
                && today.timeIntervalSince($0.date) < 36 * 24 * 60 * 60 }
            .sorted { $0.date > $1.date }
            .prefix(3)
        let offices = recent.filter { $0.dayType == .office }.count
        if recent.count >= 2 {
            let name = today.formatted(.dateTime.weekday(.wide))
            if offices * 2 > recent.count {
                return Guess(dayType: .office, reason: "\(name)s have been office days lately")
            }
            if offices > 0 {
                return Guess(dayType: .home, reason: "\(name)s have mostly been home days lately")
            }
        }

        if meetingsWithRoom >= 2, meetingsWithRoom * 2 >= meetings {
            return Guess(dayType: .office,
                         reason: "\(meetingsWithRoom) of today’s meetings have a room booked")
        }
        return Guess(dayType: .home, reason: nil)
    }

    private static let leavePhrases = ["out of office", "ooo", "off", "leave", "vacation", "holiday", "pto"]
    private static let officePhrases = ["office", "in office", "wfo", "on site", "onsite", "in person"]
    private static let homePhrases = ["wfh", "home", "remote", "working from home", "work from home"]
}
#endif

import Foundation

/// A day as you'd like it to go, independent of what the calendar says: when
/// it ends, the few things that have a time of their own (a workout, lunch),
/// and whether you're at a standing desk. Focus and breaks fill whatever's
/// left, so they aren't listed here. The end is a time to finish by, not a
/// session: the plan runs up to it, and the day's wrap-up is offered there.
///
/// There's no start: the day starts when you start it — up early, the plan
/// runs from then — so only the end is worth saying.
///
/// One per `DayType`. The planner turns it, plus today's calendar, into a
/// plan — recomputed whenever anything changes, never edited by hand.
struct DayTemplate: Codable, Equatable {
    var dayType: DayType
    /// When the day finishes, in minutes from midnight. The home day's is the
    /// end of the working hours in preferences — see `AppState.template(for:)`
    /// — so it's never stored in two places that could disagree.
    var endMinute: Int
    /// Listed in the order they matter: when two want the same time, the
    /// earlier one gets it.
    var anchors: [DayAnchor]
    /// Sit/stand prompts run on this kind of day. Off where there's no
    /// standing desk.
    var sitStand: Bool
    /// The days of the week this kind of day is planned on, as `Calendar`
    /// numbers them (1 is Sunday). A day in neither kind's set gets no
    /// morning and no plan; a day in both is left to the morning's guess.
    var weekdays: Set<Int> = DayTemplate.workingWeek

    /// Monday to Friday — where every template starts, and where one saved
    /// before the days could be chosen lands.
    static let workingWeek: Set<Int> = [2, 3, 4, 5, 6]

    /// Whether this kind of day is planned on `date`'s weekday.
    func isPlanned(on date: Date, calendar: Calendar = .current) -> Bool {
        weekdays.contains(calendar.component(.weekday, from: date))
    }

    private enum CodingKeys: String, CodingKey {
        case dayType, endMinute, anchors, sitStand, weekdays
    }

    static func defaults(for dayType: DayType) -> DayTemplate {
        switch dayType {
        case .home:
            let workout = DayAnchor(id: "workout", name: "Workout", typeId: "move",
                                    timing: .at(minute: 11 * 60), minutes: 60, flexibility: .half)
            return DayTemplate(
                dayType: .home, endMinute: 16 * 60 + 30,
                anchors: [
                    workout,
                    DayAnchor(id: "lunch", name: "Lunch", typeId: "eat",
                              timing: .after(anchorId: workout.id), minutes: 45, flexibility: .half),
                ],
                sitStand: true)
        case .office:
            return DayTemplate(
                dayType: .office, endMinute: 17 * 60,
                anchors: [
                    DayAnchor(id: "lunch", name: "Lunch", typeId: "eat",
                              timing: .at(minute: 12 * 60 + 30), minutes: 45, flexibility: .half),
                ],
                sitStand: false)
        }
    }
}

extension DayTemplate {
    /// Leaves out anything saved to finish the day — the "Wrap up" every
    /// template used to start with. The day's end time already says when to
    /// stop; as a session it only took the last quarter hour from focus. An
    /// older template's start time is left out the same way: the day starts
    /// whenever you start it.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        dayType = try container.decode(DayType.self, forKey: .dayType)
        endMinute = try container.decode(Int.self, forKey: .endMinute)
        anchors = try container.decode([DayAnchor].self, forKey: .anchors)
            .filter { $0.timing != .atEnd }
        sitStand = try container.decode(Bool.self, forKey: .sitStand)
        weekdays = try container.decodeIfPresent(Set<Int>.self, forKey: .weekdays) ?? Self.workingWeek
    }
}

/// One of the few things in a day with a time of its own.
struct DayAnchor: Codable, Equatable, Identifiable {
    enum Timing: Codable, Equatable {
        /// Ideally at this minute of the day.
        case at(minute: Int)
        /// Straight after another anchor, wherever that one lands.
        case after(anchorId: String)
        /// Finishing the day. Only ever read from an older template, and
        /// dropped as it's read: the day's end time is the finish now.
        case atEnd
    }

    /// How far from its ideal time an anchor may move before it counts as
    /// displaced rather than just flexible.
    enum Flexibility: Int, Codable, CaseIterable, Identifiable {
        case exact = 0
        case quarter = 15
        case half = 30
        case hour = 60
        case twoHours = 120

        var id: Int { rawValue }

        var label: String {
            switch self {
            case .exact: "Exact"
            case .quarter: "±15m"
            case .half: "±30m"
            case .hour: "±1h"
            case .twoHours: "±2h"
            }
        }
    }

    var id: String
    var name: String
    /// The session type it runs as.
    var typeId: String
    var timing: Timing
    var minutes: Int
    var flexibility: Flexibility

    /// As short as it may be squeezed on a busy day before it moves instead:
    /// half, but never under ten minutes.
    var minMinutes: Int { min(minutes, max(10, (minutes / 2) / 5 * 5)) }
}

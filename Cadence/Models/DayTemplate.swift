import Foundation

/// A day as you'd like it to go, independent of what the calendar says: when
/// it ends, the few things that have a time of their own (a workout, lunch, a
/// wrap-up), and whether you're at a standing desk. Focus and breaks fill
/// whatever's left, so they aren't listed here.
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

    static func defaults(for dayType: DayType) -> DayTemplate {
        switch dayType {
        case .home:
            let workout = DayAnchor(id: "workout", name: "Workout", typeId: "move",
                                    timing: .at(minute: 11 * 60), minutes: 60, flexibility: .half)
            return DayTemplate(
                dayType: .home, endMinute: 16 * 60 + 30,
                anchors: [
                    workout,
                    DayAnchor(id: "lunch", name: "Lunch", typeId: "needs",
                              timing: .after(anchorId: workout.id), minutes: 45, flexibility: .half),
                    DayAnchor(id: "wrapup", name: "Wrap up", typeId: "focus",
                              timing: .atEnd, minutes: 15, flexibility: .exact),
                ],
                sitStand: true)
        case .office:
            return DayTemplate(
                dayType: .office, endMinute: 17 * 60,
                anchors: [
                    DayAnchor(id: "lunch", name: "Lunch", typeId: "needs",
                              timing: .at(minute: 12 * 60 + 30), minutes: 45, flexibility: .half),
                    DayAnchor(id: "wrapup", name: "Wrap up", typeId: "focus",
                              timing: .atEnd, minutes: 15, flexibility: .exact),
                ],
                sitStand: false)
        }
    }
}

/// One of the few things in a day with a time of its own.
struct DayAnchor: Codable, Equatable, Identifiable {
    enum Timing: Codable, Equatable {
        /// Ideally at this minute of the day.
        case at(minute: Int)
        /// Straight after another anchor, wherever that one lands.
        case after(anchorId: String)
        /// Finishing the day.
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

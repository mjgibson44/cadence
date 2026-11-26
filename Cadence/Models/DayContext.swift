import Foundation

/// Which kind of day a day was. Only two for now; the ideal-day templates
/// that will hang off each are still to come, which is why the stored form is
/// just the raw name.
enum DayType: String, Codable, CaseIterable, Identifiable {
    case home
    case office

    var id: String { rawValue }

    var label: String {
        switch self {
        case .home: "Home day"
        case .office: "Office day"
        }
    }
}

/// What a day was, as opposed to what happened in it: where it was spent, and
/// whether it was so far off the usual path that nothing should be learned
/// from it. Kept per day so learning can read it before it counts the day —
/// an office day teaches the office day, and an unusual one teaches nothing.
///
/// History is untouched either way: an unusual day's sessions still show on
/// the Day page and in every summary.
struct DayContext: Codable, Equatable {
    var dateKey: String
    /// Nil when nobody has said, which reads as a home day.
    var dayType: DayType?
    /// Leave this day out of learning.
    var isUnusual: Bool
    /// When the day was started from the morning sheet.
    var startedAt: Date?
    /// The morning sheet was waved away: don't ask again today.
    var skippedMorning: Bool
    /// "End my day": the plan's over and Cadence is quiet until tomorrow.
    var endedAt: Date?
    /// When this one day should finish, in minutes from midnight, set on the
    /// morning sheet — up at six, you might be done by two. Nil keeps the
    /// ideal day's end.
    var endMinute: Int?
    /// The ideal day's anchors — a workout, lunch — answered "Not today":
    /// left out of the plan until tomorrow. Kept with the day rather than in
    /// memory, so a relaunch or the other device doesn't bring them back.
    var droppedAnchors: [String]
    /// Today's lunch and workout, set on the morning sheet. Nil keeps the
    /// ideal day's.
    var setup: DaySetup?

    init(dateKey: String, dayType: DayType? = nil, isUnusual: Bool = false,
         startedAt: Date? = nil, skippedMorning: Bool = false, endedAt: Date? = nil,
         endMinute: Int? = nil, droppedAnchors: [String] = [], setup: DaySetup? = nil) {
        self.dateKey = dateKey
        self.dayType = dayType
        self.isUnusual = isUnusual
        self.startedAt = startedAt
        self.skippedMorning = skippedMorning
        self.endedAt = endedAt
        self.endMinute = endMinute
        self.droppedAnchors = droppedAnchors
        self.setup = setup
    }

    /// The morning has been answered one way or the other — ending the day
    /// counts too.
    var isMorningHandled: Bool { startedAt != nil || skippedMorning || endedAt != nil }

    /// The day type to plan and learn with.
    var resolvedDayType: DayType { dayType ?? .home }

    /// Nothing has been said about this day.
    var isEmpty: Bool { dayType == nil && !isUnusual && !isMorningHandled && droppedAnchors.isEmpty }

    private enum CodingKeys: String, CodingKey {
        case dateKey, dayType, isUnusual, startedAt, skippedMorning, endedAt, endMinute, droppedAnchors, setup
    }

    /// Hand-written so a day type added by a later build reads as "not said"
    /// here rather than failing the whole record.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        dateKey = try container.decode(String.self, forKey: .dateKey)
        dayType = (try? container.decodeIfPresent(String.self, forKey: .dayType))
            .flatMap { $0 }
            .flatMap(DayType.init(rawValue:))
        isUnusual = try container.decodeIfPresent(Bool.self, forKey: .isUnusual) ?? false
        startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt)
        skippedMorning = try container.decodeIfPresent(Bool.self, forKey: .skippedMorning) ?? false
        endedAt = try container.decodeIfPresent(Date.self, forKey: .endedAt)
        endMinute = try container.decodeIfPresent(Int.self, forKey: .endMinute)
        droppedAnchors = try container.decodeIfPresent([String].self, forKey: .droppedAnchors) ?? []
        setup = try? container.decodeIfPresent(DaySetup.self, forKey: .setup)
    }
}

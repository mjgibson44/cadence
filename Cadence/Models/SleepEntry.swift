import Foundation

/// One night of sleep, keyed by the wake date. Times are minutes relative to
/// midnight of that date: bedtime is negative when it falls the evening
/// before (9:30pm → -150), wake is positive (7:00am → 420).
struct SleepEntry: Codable, Equatable {
    var dateKey: String // yyyy-MM-dd of the morning you woke up
    var bedMinutes: Int?
    var wakeMinutes: Int?

    /// The Sleep grid's night window: 9:00pm the evening before → 1:00am.
    static let nightWindow = (-180, 60)
    /// The morning window: 6:00am → 10:00am.
    static let morningWindow = (360, 600)
    static let slotMinutes = 15
    static let slotsPerWindow = 16
    static var slotsPerHour: Int { 60 / slotMinutes }

    /// 0-based 15-minute slot inside the night window, nil when out of range.
    var bedSlot: Int? { Self.slot(for: bedMinutes, window: Self.nightWindow) }
    var wakeSlot: Int? { Self.slot(for: wakeMinutes, window: Self.morningWindow) }

    /// The full night's duration: bedtime (possibly the evening before, stored
    /// negative) through wake. Nil until both ends are entered.
    var nightDurationMinutes: Int? {
        guard let bedMinutes, let wakeMinutes, wakeMinutes > bedMinutes else { return nil }
        return wakeMinutes - bedMinutes
    }

    static func slot(for minutes: Int?, window: (Int, Int)) -> Int? {
        guard let minutes, minutes >= window.0, minutes < window.1 else { return nil }
        return (minutes - window.0) / slotMinutes
    }

    static func minutes(forSlot slot: Int, window: (Int, Int)) -> Int {
        window.0 + slot * slotMinutes
    }
}

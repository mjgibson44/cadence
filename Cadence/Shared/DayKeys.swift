import Foundation

/// "yyyy-MM-dd" — the key every store files a day under, and the only form a
/// date takes in the widget snapshot.
///
/// Split out of `DayRows` so the widget extension gets the conversion without
/// the row builders, which are about laying out a list the widget never draws.
/// One formatter, shared, because two would eventually disagree.
enum DayKey {
    static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func key(for date: Date) -> String {
        formatter.string(from: date)
    }

    static func date(for key: String) -> Date? {
        formatter.date(from: key)
    }

    /// The Monday at or before `date`. Cadence's weeks run Monday to Sunday
    /// regardless of locale — a Sunday-first calendar would put the week's
    /// last day at the top of its own card.
    static func startOfWeek(containing date: Date) -> Date {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        // Calendar's weekday is 1 = Sunday; we want 0 = Monday … 6 = Sunday.
        let offset = (calendar.component(.weekday, from: day) + 5) % 7
        return calendar.date(byAdding: .day, value: -offset, to: day)!
    }
}

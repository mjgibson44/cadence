import CoreGraphics
import Foundation

struct ClockArcSpan: Equatable {
    var start: Double
    var end: Double
}

enum ClockGeometry {
    /// Maps local wall-clock time onto a conceptual 24-hour face. Midnight is
    /// fraction 0 (bottom), noon is 0.5 (top), and time advances clockwise.
    static func fraction(of date: Date, on day: Date, calendar: Calendar = .current) -> Double {
        let dayStart = calendar.startOfDay(for: day)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        if date <= dayStart { return 0 }
        if date >= nextDay { return 1 }

        let parts = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let seconds = Double(parts.hour ?? 0) * 3_600
            + Double(parts.minute ?? 0) * 60
            + Double(parts.second ?? 0)
            + Double(parts.nanosecond ?? 0) / 1_000_000_000
        return min(1, max(0, seconds / 86_400))
    }

    static func span(
        from start: Date,
        to end: Date,
        on day: Date,
        minimumFraction: Double = 0,
        calendar: Calendar = .current
    ) -> ClockArcSpan? {
        guard end > start else { return nil }
        let dayStart = calendar.startOfDay(for: day)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        guard end > dayStart, start < nextDay else { return nil }

        var startFraction = fraction(of: max(start, dayStart), on: day, calendar: calendar)
        var endFraction = fraction(of: min(end, nextDay), on: day, calendar: calendar)
        let minimum = max(0, minimumFraction)
        if endFraction - startFraction < minimum {
            endFraction = min(1, startFraction + minimum)
            if endFraction - startFraction < minimum {
                startFraction = max(0, endFraction - minimum)
            }
        }
        return ClockArcSpan(start: startFraction, end: endFraction)
    }

    static func point(fraction: Double, radius: CGFloat, center: CGPoint) -> CGPoint {
        let angle = fraction * 2 * Double.pi + Double.pi / 2
        return CGPoint(
            x: center.x + CGFloat(cos(angle)) * radius,
            y: center.y + CGFloat(sin(angle)) * radius
        )
    }
}

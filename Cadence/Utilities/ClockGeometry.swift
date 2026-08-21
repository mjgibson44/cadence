import CoreGraphics
import Foundation

/// Maps wall-clock time onto a "work day" dial. The day window
/// (start → end) is wrapped around the ring starting at the top and advancing
/// clockwise, leaving a small gap near the top for off-hours. The window is
/// usually the configured work day, but it stretches to cover any session that
/// starts earlier or runs later.
///
/// Circle fractions are measured with 0 at the top of the face and increase
/// clockwise, so `fraction == 0` is the day start (sun) and
/// `fraction == 1 - gapFraction` is the day end (moon).
struct ClockDial {
    /// Minutes from midnight the shown day window starts.
    let startMinutes: Int
    /// Minutes from midnight the shown day window ends.
    let endMinutes: Int
    /// Portion of the full circle reserved for the off-hours gap at the top.
    var gapFraction: Double = Constants.Day.offHoursGapFraction

    /// Length of the day window in minutes (never zero).
    var spanMinutes: Double { max(1, Double(endMinutes - startMinutes)) }

    /// Fraction of the circle the day window occupies.
    var activeSpan: Double { 1 - gapFraction }

    /// Circle fraction for a time of day, or nil when the time falls in the
    /// off-hours gap (outside the day window).
    func fraction(for date: Date, calendar: Calendar = .current) -> Double? {
        fraction(forMinute: Self.minuteOfDay(date, calendar: calendar))
    }

    func fraction(forMinute minute: Double) -> Double? {
        guard minute >= Double(startMinutes), minute <= Double(endMinutes) else { return nil }
        return progress(minute) * activeSpan
    }

    /// Like `fraction(forMinute:)` but clamps out-of-window times to the nearest
    /// edge so event arcs that spill past the window still render.
    func clampedFraction(forMinute minute: Double) -> Double {
        let clamped = min(max(minute, Double(startMinutes)), Double(endMinutes))
        return progress(clamped) * activeSpan
    }

    /// Whether an event spanning [startMinute, endMinute] touches the day window.
    func intersectsDay(startMinute: Double, endMinute: Double) -> Bool {
        endMinute > Double(startMinutes) && startMinute < Double(endMinutes)
    }

    private func progress(_ minute: Double) -> Double {
        (minute - Double(startMinutes)) / spanMinutes
    }

    static func minuteOfDay(_ date: Date, calendar: Calendar = .current) -> Double {
        let p = calendar.dateComponents([.hour, .minute, .second], from: date)
        return Double(p.hour ?? 0) * 60 + Double(p.minute ?? 0) + Double(p.second ?? 0) / 60
    }

    /// Point on the dial for a circle fraction (0 = top, increasing clockwise).
    static func point(fraction: Double, radius: CGFloat, center: CGPoint) -> CGPoint {
        let angle = fraction * 2 * Double.pi - Double.pi / 2
        return CGPoint(
            x: center.x + CGFloat(cos(angle)) * radius,
            y: center.y + CGFloat(sin(angle)) * radius
        )
    }
}

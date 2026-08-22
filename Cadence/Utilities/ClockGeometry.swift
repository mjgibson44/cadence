import CoreGraphics
import Foundation

/// A fixed 24-hour dial. Noon sits at the top and time runs clockwise, so
/// 6am is west (left), 12pm north (top), 6pm east (right), 12am south (bottom).
/// Because the mapping is fixed, the face never reflows as the day's sessions
/// or the work-day window change.
struct ClockDial {
    /// Circle fraction (0 = top, increasing clockwise) for a minute of the day,
    /// normalised to `[0, 1)`. Noon (720) maps to 0.
    func fraction(forMinute minute: Double) -> Double {
        var f = (minute - 12 * 60) / (24 * 60)
        f = f.truncatingRemainder(dividingBy: 1)
        if f < 0 { f += 1 }
        return f
    }

    func fraction(for date: Date, calendar: Calendar = .current) -> Double {
        fraction(forMinute: Self.minuteOfDay(date, calendar: calendar))
    }

    static func minuteOfDay(_ date: Date, calendar: Calendar = .current) -> Double {
        let p = calendar.dateComponents([.hour, .minute, .second], from: date)
        return Double(p.hour ?? 0) * 60 + Double(p.minute ?? 0) + Double(p.second ?? 0) / 60
    }

    /// Point on the dial for a circle fraction (0 = top, increasing clockwise).
    func point(fraction: Double, radius: CGFloat, center: CGPoint) -> CGPoint {
        Self.point(fraction: fraction, radius: radius, center: center)
    }

    static func point(fraction: Double, radius: CGFloat, center: CGPoint) -> CGPoint {
        let angle = fraction * 2 * Double.pi - Double.pi / 2
        return CGPoint(
            x: center.x + CGFloat(cos(angle)) * radius,
            y: center.y + CGFloat(sin(angle)) * radius
        )
    }
}

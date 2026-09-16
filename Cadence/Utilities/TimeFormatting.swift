import Foundation

enum TimeFormatting {
    /// Formats seconds into "MM:SS"
    static func mmss(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(ceil(seconds)))
        let m = total / 60
        let s = total % 60
        return String(format: "%02d:%02d", m, s)
    }

    /// A session's clock: "24:31", or "1:04:12" once an hour is in play,
    /// and prefixed with "+" while it counts overtime up rather than down.
    ///
    /// The menu bar used to format its own with `mmss`, which has no hours —
    /// so a two-hour session (a stock preset) read "120:00" up there and
    /// "1:59:47" everywhere else.
    static func sessionClock(_ seconds: TimeInterval, isOvertime: Bool = false) -> String {
        let total = max(0, Int(ceil(seconds)))
        let body = total >= 3600
            ? String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
            : mmss(seconds)
        return isOvertime ? "+" + body : body
    }

    /// Formats seconds into a short label like "25m" or "1h 30m"
    static func shortDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0 {
            return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
        }
        return "\(minutes)m"
    }

    /// Formats minutes into a label for duration buttons
    static func durationLabel(minutes: Int) -> String {
        if minutes >= 60 {
            let h = minutes / 60
            let m = minutes % 60
            return m > 0 ? "\(h)h \(m)m" : "\(h)h"
        }
        return "\(minutes)m"
    }

    /// Formats minutes into stats display like "2d 05h 30m", "05h 30m", or "30m"
    static func statsDuration(minutes: Int) -> String {
        let days = minutes / (24 * 60)
        let hours = (minutes % (24 * 60)) / 60
        let mins = minutes % 60
        if days > 0 {
            return String(format: "%dd %02dh %02dm", days, hours, mins)
        } else if hours > 0 {
            return String(format: "%dh %02dm", hours, mins)
        }
        return "\(mins)m"
    }

    /// Formats a Date into "h:mm a" for event times
    static func eventTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: date)
    }

    /// Minutes relative to midnight (may be negative for the previous
    /// evening) → "9:30pm". Used by the Sleep views.
    static func clockLabel(minutesFromMidnight: Int) -> String {
        let (time, suffix) = clockParts(minutesFromMidnight: minutesFromMidnight)
        return time + suffix
    }

    /// A session's span as "9:00-10:30am". The am/pm is written once when both
    /// ends share it and on both when they don't ("11:30am-1:15pm"), which
    /// keeps the common case short enough for the summary's time column
    /// without leaving a morning session indistinguishable from an evening one.
    static func clockRange(from start: Date, to end: Date) -> String {
        let (startTime, startSuffix) = clockParts(minutesFromMidnight: minutesFromMidnight(of: start))
        let (endTime, endSuffix) = clockParts(minutesFromMidnight: minutesFromMidnight(of: end))
        guard startSuffix == endSuffix else {
            return "\(startTime)\(startSuffix)-\(endTime)\(endSuffix)"
        }
        return "\(startTime)-\(endTime)\(endSuffix)"
    }

    /// The Day rows' terse clock: no am/pm — the rows sit inside a dated day
    /// and read in order, so the half-day suffix says nothing the neighbours
    /// don't — but minutes always written ("7:30", "10:00"), so every time
    /// reads as a time.
    static func compactClock(minutesFromMidnight: Int) -> String {
        let normalized = ((minutesFromMidnight % 1440) + 1440) % 1440
        var hour = (normalized / 60) % 12
        if hour == 0 { hour = 12 }
        return String(format: "%d:%02d", hour, normalized % 60)
    }

    static func compactClock(of date: Date) -> String {
        compactClock(minutesFromMidnight: minutesFromMidnight(of: date))
    }

    /// "7:30-7:45", "10:00-11:15" — a session's span in the terse clock.
    static func compactRange(from start: Date, to end: Date) -> String {
        "\(compactClock(of: start))-\(compactClock(of: end))"
    }

    /// The sleep row's duration: "9hrs", or "8.5hrs" on a half hour.
    static func sleepHours(minutes: Int) -> String {
        let hours = Double(minutes) / 60
        return hours == hours.rounded()
            ? "\(Int(hours))hrs"
            : String(format: "%.1fhrs", hours)
    }

    static func minutesFromMidnight(of date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// The clock face and its suffix separately, so a range can share one.
    private static func clockParts(minutesFromMidnight: Int) -> (time: String, suffix: String) {
        let normalized = ((minutesFromMidnight % 1440) + 1440) % 1440
        let hour24 = normalized / 60
        let minute = normalized % 60
        var hour = hour24 % 12
        if hour == 0 { hour = 12 }
        return (String(format: "%d:%02d", hour, minute), hour24 < 12 ? "am" : "pm")
    }
}

import XCTest

/// The app plans against the real clock, so a test that starts a session
/// "now" and expects lunch or a break to follow only passes at the right
/// time of day — and CI runs on UTC, where a 4 p.m. merge is 11 p.m.
/// `pinLocalHour` sets the time zone so that it's about `hour` o'clock
/// locally for the rest of the test, and puts the real one back after.
extension XCTestCase {
    func pinLocalHour(_ hour: Int) {
        let saved = NSTimeZone.default
        NSTimeZone.default = Self.zone(whereItIs: hour)
        addTeardownBlock { NSTimeZone.default = saved }
    }

    /// A whole-hour offset from UTC that puts the local hour at `hour`.
    static func zone(whereItIs hour: Int, at now: Date = Date()) -> TimeZone {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        var hours = hour - utc.component(.hour, from: now)
        if hours > 14 { hours -= 24 }
        if hours < -12 { hours += 24 }
        return TimeZone(secondsFromGMT: hours * 3600)!
    }
}

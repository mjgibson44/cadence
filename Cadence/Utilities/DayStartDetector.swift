#if os(macOS)
import Foundation

/// Notices the morning: the first *sustained* use of the computer after a
/// long rest, once per day. Fed one reading a minute of how long ago the last
/// keystroke or mouse movement was; pure, so its rules can be tested without
/// a keyboard.
///
/// "Sustained" means input in two consecutive readings — a mouse nudged on
/// the way past the desk, or a machine woken by Power Nap, doesn't start the
/// day. "After a long rest" means no sustained use in the three hours before,
/// so working past midnight doesn't count as starting the next day at 00:10.
struct DayStartDetector {
    struct DayStart: Equatable {
        /// When the input that started it happened.
        let at: Date
        /// False when this process hadn't seen a rest yet — it launched into
        /// the middle of a day it can't vouch for the start of.
        let restObserved: Bool
    }

    /// Input within this long of a reading counts as being at the computer.
    static let activeWithin: TimeInterval = 60
    /// Readings further apart than this aren't consecutive. The timer stops
    /// while the Mac sleeps, so without it the first reading of the morning
    /// would pair with the last one of the night before.
    static let maxReadingGap: TimeInterval = 150
    static let restGap: TimeInterval = 3 * 60 * 60
    /// Nothing before this counts as a morning, however long the rest.
    static let earliestHour = 4

    /// The day already started, so a relaunch doesn't start it twice.
    var startedDayKey: String?
    /// The previous reading, and its input moment when it was active.
    private var previousReadingAt: Date?
    private var previousInputAt: Date?
    /// The last reading that was part of sustained use.
    private var lastSustainedAt: Date?

    init(startedDayKey: String? = nil) {
        self.startedDayKey = startedDayKey
    }

    /// Takes one reading; returns the day's start the moment it's certain.
    mutating func reading(at now: Date, secondsSinceInput: TimeInterval,
                          calendar: Calendar = .current) -> DayStart? {
        let active = secondsSinceInput < Self.activeWithin
        let inputAt = now.addingTimeInterval(-secondsSinceInput)
        let previousWasJustNow = previousReadingAt
            .map { now.timeIntervalSince($0) <= Self.maxReadingGap } ?? false
        let startedAt = previousWasJustNow ? previousInputAt : nil
        defer {
            previousReadingAt = now
            previousInputAt = active ? inputAt : nil
        }
        guard active, let startedAt else { return nil }

        // Two readings running: sustained use.
        let lastSustained = lastSustainedAt
        lastSustainedAt = now
        let rested = lastSustained.map { now.timeIntervalSince($0) >= Self.restGap }
        guard rested ?? true else { return nil }

        let dayKey = DayRows.key(for: startedAt)
        guard startedDayKey != dayKey,
              calendar.component(.hour, from: startedAt) >= Self.earliestHour else { return nil }
        startedDayKey = dayKey
        return DayStart(at: startedAt, restObserved: rested != nil)
    }
}
#endif

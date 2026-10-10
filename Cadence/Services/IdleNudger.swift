#if os(macOS)
import AppKit
import CoreGraphics
import Foundation
import Observation

/// Nudges the user when they're actively using the computer but haven't
/// started a session in a while — and, since it's already reading the
/// keyboard and mouse once a minute, notices when the day starts.
///
/// Every threshold that isn't about this class's own pacing — whether to
/// nudge at all, how long counts as "a while", and which hours and days the
/// reminder is awake for — comes from `PreferencesStore` and is read on each
/// tick, so changing a setting takes effect without restarting the timer.
@Observable
final class IdleNudger {
    private weak var appState: AppState?
    private var timer: Timer?
    private var lastNudgeAt: Date?
    private(set) var lastSessionActivityAt: Date = Date()

    private static let tickInterval: TimeInterval = 60
    private static let nudgeCooldown: TimeInterval = 10 * 60
    private static let recentInputThreshold: Double = 60

    /// Remembered across launches, so a relaunch mid-morning doesn't start
    /// the same day twice.
    private static let startedDayKey = "cadence.dayStartedFor"
    private var dayStart = DayStartDetector(
        startedDayKey: UserDefaults.standard.string(forKey: IdleNudger.startedDayKey)
    )

    func attach(to state: AppState) {
        appState = state
    }

    func start() {
        stop()
        let t = Timer.scheduledTimer(withTimeInterval: Self.tickInterval, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Reset the "no session" clock — call when a session starts or ends.
    func noteSessionActivity() {
        lastSessionActivityAt = Date()
    }

    private func tick() {
        guard let appState else { return }
        let now = Date()
        let idle = Self.secondsSinceLastInput()

        // Ahead of every guard below: the day starts whether or not
        // reminders are on, a session is running, or it's a working day.
        if let start = dayStart.reading(at: now, secondsSinceInput: idle) {
            if !SyncService.isRunningTests {
                UserDefaults.standard.set(dayStart.startedDayKey, forKey: Self.startedDayKey)
            }
            appState.noteDayStarted(start)
        }

        let preferences = appState.preferences
        // The timer keeps running while nudges are off so flipping the
        // setting back on needs no restart.
        guard preferences.idleNudgesEnabled, preferences.sessionsEnabled else { return }
        guard appState.activeSession == nil else { return }
        // With the day's plan running itself there's nothing to nudge about:
        // the autopilot offers what's next.
        guard !appState.isPiloting else { return }
        // Ended for the day: no nudging until tomorrow.
        guard !appState.isDayEnded else { return }

        // A day you've started counts as working hours, however early.
        guard preferences.isWithinWorkday(now) || appState.isDayUnderWay(at: now) else { return }
        let sessionFreeThreshold = TimeInterval(preferences.idleAfterMinutes) * 60
        guard now.timeIntervalSince(lastSessionActivityAt) > sessionFreeThreshold else { return }
        if let last = lastNudgeAt, now.timeIntervalSince(last) < Self.nudgeCooldown { return }

        guard idle < Self.recentInputThreshold else { return }

        lastNudgeAt = now
        DispatchQueue.main.async { [weak appState] in
            appState?.showIdleNudge()
        }
    }

    /// Seconds since the last keystroke, click or mouse movement anywhere —
    /// shared with the autopilot, which needs to know the same thing.
    static func secondsSinceLastInput() -> Double {
        // ~0 (all-1s bit pattern) is the documented "any event" sentinel.
        let anyEvent = CGEventType(rawValue: ~0) ?? .null
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyEvent)
    }
}
#else
import Foundation
import Observation

/// iOS has no system-wide idle signal (and no always-running process), so the
/// nudge is inert there. Same API so AppState needs no platform branches.
@Observable
final class IdleNudger {
    private(set) var lastSessionActivityAt: Date = Date()
    func attach(to state: AppState) {}
    func start() {}
    func stop() {}
    func noteSessionActivity() { lastSessionActivityAt = Date() }
}
#endif

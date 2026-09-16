#if os(macOS)
import AppKit
import CoreGraphics
import Foundation
import Observation

/// Nudges the user when they're actively using the computer but haven't
/// started a session in a while.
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
        let preferences = appState.preferences
        // The timer keeps running while nudges are off so flipping the
        // setting back on needs no restart.
        guard preferences.idleNudgesEnabled else { return }
        guard appState.activeSession == nil else { return }

        let now = Date()
        guard preferences.isWithinWorkday(now) else { return }
        let sessionFreeThreshold = TimeInterval(preferences.idleAfterMinutes) * 60
        guard now.timeIntervalSince(lastSessionActivityAt) > sessionFreeThreshold else { return }
        if let last = lastNudgeAt, now.timeIntervalSince(last) < Self.nudgeCooldown { return }

        let idle = secondsSinceLastInput()
        guard idle < Self.recentInputThreshold else { return }

        lastNudgeAt = now
        DispatchQueue.main.async { [weak appState] in
            appState?.showIdleNudge()
            NotificationService.shared.sendIdleNudge()
        }
    }

    private func secondsSinceLastInput() -> Double {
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

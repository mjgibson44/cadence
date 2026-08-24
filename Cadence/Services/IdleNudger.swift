#if os(macOS)
import AppKit
import CoreGraphics
import Foundation
import Observation

/// Nudges the user during typical working hours when they're actively using
/// the computer but haven't started a session in a while.
@Observable
final class IdleNudger {
    private weak var appState: AppState?
    private var timer: Timer?
    private var lastNudgeAt: Date?
    private(set) var lastSessionActivityAt: Date = Date()
    private var suppressedUntil: Date? = {
        if let ts = UserDefaults.standard.object(forKey: "cadence.idleSuppressedUntil") as? Double {
            return Date(timeIntervalSince1970: ts)
        }
        return nil
    }()

    private static let tickInterval: TimeInterval = 60
    private static let nudgeCooldown: TimeInterval = 10 * 60
    private static let sessionFreeThreshold: TimeInterval = 5 * 60
    private static let recentInputThreshold: Double = 60
    private static let workStartHour = 8
    private static let workEndHour = 16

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

    /// Silence nudges through midnight tonight (user ended their work day).
    func suppressUntilTomorrow() {
        let cal = Calendar.current
        let tomorrow = cal.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        let startOfTomorrow = cal.startOfDay(for: tomorrow)
        suppressedUntil = startOfTomorrow
        UserDefaults.standard.set(startOfTomorrow.timeIntervalSince1970, forKey: "cadence.idleSuppressedUntil")
    }

    private func tick() {
        guard let appState else { return }
        guard appState.activeSession == nil else { return }

        let now = Date()
        if let until = suppressedUntil, now < until { return }
        guard Self.isWorkingHours(now: now) else { return }
        guard now.timeIntervalSince(lastSessionActivityAt) > Self.sessionFreeThreshold else { return }
        if let last = lastNudgeAt, now.timeIntervalSince(last) < Self.nudgeCooldown { return }

        let idle = secondsSinceLastInput()
        guard idle < Self.recentInputThreshold else { return }

        lastNudgeAt = now
        DispatchQueue.main.async { [weak appState] in
            appState?.showIdleNudge()
            NotificationService.shared.sendIdleNudge()
        }
    }

    private static func isWorkingHours(now: Date) -> Bool {
        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: now) // 1 = Sun, 7 = Sat
        guard (2...6).contains(weekday) else { return false }
        let hour = cal.component(.hour, from: now)
        return hour >= workStartHour && hour < workEndHour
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
    func suppressUntilTomorrow() {}
}
#endif

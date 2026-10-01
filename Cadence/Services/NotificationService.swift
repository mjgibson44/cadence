#if os(macOS)
import AppKit
#endif
import UserNotifications

final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()
    private let center = UNUserNotificationCenter.current()

    private override init() {
        super.init()
        center.delegate = self
    }

    // Deliver notifications even when the app is in the foreground
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func requestPermission() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    func playSessionEndSound() {
        #if os(macOS)
        NSSound(named: "Funk")?.play()
        #endif
    }

    /// Something needs you: a block about to start, a workout due, time to
    /// stand. Quieter than the end-of-session sound.
    func playPromptSound() {
        #if os(macOS)
        NSSound(named: "Glass")?.play()
        #endif
    }

    func sendSessionComplete(mode: SessionMode) {
        playSessionEndSound()
        let content = UNMutableNotificationContent()
        switch mode {
        case .focus:
            content.title = "Focus Session Complete"
            content.body = "Great work! Time to take a break."
        case .break:
            content.title = "Break Over"
            content.body = "Ready to get back to work?"
        }
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: Constants.Notification.sessionCompleteID,
            content: content,
            trigger: nil
        )
        center.add(request)
    }

    func sendPostureSwitch(to phase: PosturePhase) {
        playSessionEndSound()
        let content = UNMutableNotificationContent()
        content.title = "Time to \(phase.label)"
        switch phase {
        case .stand:
            content.body = "Stand up and stretch! Your sitting phase is complete."
        case .sit:
            content.body = "You can sit down now. Nice work standing!"
        }
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: Constants.Notification.postureSwitch,
            content: content,
            trigger: nil
        )
        center.add(request)
    }

    func sendMeetingWarning(heading: String, eventTitle: String, minutesAway: Int) {
        let content = UNMutableNotificationContent()
        content.title = heading
        content.body = "\(eventTitle) starts in \(minutesAway) minutes."
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: Constants.Notification.meetingWarningID,
            content: content,
            trigger: nil
        )
        center.add(request)
    }

    func sendIdleNudge() {
        let content = UNMutableNotificationContent()
        content.title = "No session running"
        content.body = "You've been at your computer for a while. Start a session to stay on track."
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "cadence.idleNudge",
            content: content,
            trigger: nil
        )
        center.add(request)
    }

    /// The autopilot is about to start a block, or just has.
    func sendAutopilot(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: "cadence.autopilot", content: content, trigger: nil)
        center.add(request)
    }

    func cancelAll() {
        center.removeAllPendingNotificationRequests()
    }
}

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

    func cancelAll() {
        center.removeAllPendingNotificationRequests()
    }
}

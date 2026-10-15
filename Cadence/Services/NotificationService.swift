#if os(macOS)
import AppKit
#endif
import UserNotifications

final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()
    private let center = UNUserNotificationCenter.current()

    /// A reminder answered from its notification — a button, or the
    /// notification itself tapped (`.none`). Set by `AppState`, which acts on
    /// it; the app may have been launched in the background just for this.
    var onReminderAction: ((Reminder.Kind, Reminder.Action, [AnyHashable: Any]) -> Void)?

    private override init() {
        super.init()
        center.delegate = self
        #if os(iOS)
        center.setNotificationCategories(Self.categories)
        #endif
    }

    /// Reminders the app is already saying on screen stay quiet while it's in
    /// front; anything else shows as usual.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        if notification.request.identifier.hasPrefix(Self.reminderPrefix) { return [] }
        return [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        let request = response.notification.request
        guard request.identifier.hasPrefix(Self.reminderPrefix),
              let kind = (request.content.userInfo["kind"] as? String).flatMap(Reminder.Kind.init) else { return }
        var info = request.content.userInfo
        var action = Reminder.Action.none
        switch response.actionIdentifier {
        case Self.acceptAction:
            action = (info["action"] as? String).flatMap(Reminder.Action.init) ?? .none
        case Self.snoozeAction:
            info["snooze"] = true
        case Self.extendAction:
            info["extend"] = true
        case Self.skipAction:
            info["skip"] = true
        case Self.notTodayAction:
            info["notToday"] = true
        default:
            break
        }
        let answered = info
        await MainActor.run { [onReminderAction] in onReminderAction?(kind, action, answered) }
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

    func cancelAll() {
        center.removeAllPendingNotificationRequests()
    }

    // MARK: - Reminders

    static let reminderPrefix = "lantern.reminder."
    private static let acceptAction = "lantern.accept"
    private static let snoozeAction = "lantern.snooze"
    private static let extendAction = "lantern.extend"
    private static let skipAction = "lantern.skip"
    private static let notTodayAction = "lantern.notToday"

    /// What's waiting with the system now, so an unchanged day isn't handed
    /// over again every minute.
    private var scheduled: [Reminder] = []

    /// Replaces the reminders waiting with the system with these. Time
    /// Sensitive, so a Focus that lets them through does — they're the whole
    /// of the feature while the phone is put away.
    ///
    /// A plan prompt due in the next couple of minutes that the new list no
    /// longer has is left to fire unless `force`: worked out again that close
    /// to its time, the day reads it as already being said — which it is, by
    /// the notification about to arrive. Anything else is replaced, and a
    /// change you made yourself forces, so nothing you've just answered
    /// arrives a moment later.
    func schedule(_ reminders: [Reminder], now: Date = Date(), force: Bool = false) {
        #if os(iOS)
        guard force || reminders != scheduled else { return }
        scheduled = reminders
        let center = center
        center.getPendingNotificationRequests { pending in
            let ours = pending.filter { $0.identifier.hasPrefix(Self.reminderPrefix) }
            let listed = Set(reminders.map { Self.reminderPrefix + $0.id })
            let imminent = force ? [] : ours.filter { request in
                let info = request.content.userInfo
                let kind = (info["kind"] as? String).flatMap(Reminder.Kind.init)
                let fire = (info["fireDate"] as? Double).map(Date.init(timeIntervalSince1970:)) ?? .distantFuture
                return (kind == .plan || kind == .dayEnd) && !listed.contains(request.identifier)
                    && fire <= now.addingTimeInterval(120)
            }
            let kept = Set(imminent.map(\.identifier))
            center.removePendingNotificationRequests(
                withIdentifiers: ours.map(\.identifier).filter { !kept.contains($0) })
            for reminder in reminders where reminder.fireDate > now
                && !kept.contains(Self.reminderPrefix + reminder.id) {
                center.add(Self.request(for: reminder, now: now))
            }
        }
        #endif
    }

    #if os(iOS)
    private static func request(for reminder: Reminder, now: Date) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        content.relevanceScore = reminder.kind == .plan || reminder.kind == .posture ? 1 : 0.8
        content.categoryIdentifier = category(for: reminder)
        content.threadIdentifier = "lantern.day"
        var info: [String: Any] = ["kind": reminder.kind.rawValue, "action": reminder.action.rawValue,
                                   "fireDate": reminder.fireDate.timeIntervalSince1970]
        if let typeId = reminder.typeId { info["typeId"] = typeId }
        if let end = reminder.blockEnd { info["blockEnd"] = end.timeIntervalSince1970 }
        if let anchorId = reminder.anchorId { info["anchorId"] = anchorId }
        content.userInfo = info
        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: max(1, reminder.fireDate.timeIntervalSince(now)), repeats: false)
        return UNNotificationRequest(identifier: reminderPrefix + reminder.id, content: content, trigger: trigger)
    }

    private static func category(for reminder: Reminder) -> String {
        switch reminder.action {
        case .stand: "lantern.posture.stand"
        case .sit: "lantern.posture.sit"
        case .start: reminder.anchorId == nil ? "lantern.plan.start" : "lantern.plan.start.anchor"
        case .switchTo: reminder.anchorId == nil ? "lantern.plan.switch" : "lantern.plan.switch.anchor"
        case .end: reminder.kind == .sessionEnd ? "lantern.session.end" : "lantern.plan.end"
        case .dayEnd: "lantern.day.end"
        case .none: "lantern.plain"
        }
    }

    /// The buttons under each kind of reminder. None opens the app: each is
    /// done in the background, the way the Lock Screen's own buttons are.
    private static var categories: Set<UNNotificationCategory> {
        func category(_ id: String, _ actions: [UNNotificationAction]) -> UNNotificationCategory {
            UNNotificationCategory(identifier: id, actions: actions, intentIdentifiers: [])
        }
        func action(_ id: String, _ title: String, _ icon: String) -> UNNotificationAction {
            UNNotificationAction(identifier: id, title: title, options: [],
                                 icon: UNNotificationActionIcon(systemImageName: icon))
        }
        let snooze = action(snoozeAction, "In 10 minutes", "clock.arrow.circlepath")
        // An anchor's: Skip tries again later, Not today lets it go.
        let skip = action(skipAction, "Skip", "forward.end")
        let notToday = action(notTodayAction, "Not today", "xmark")
        return [
            category("lantern.posture.stand", [action(acceptAction, "Stand up", "figure.stand"), snooze]),
            category("lantern.posture.sit", [action(acceptAction, "Sit down", "chair.fill"), snooze]),
            category("lantern.plan.start", [action(acceptAction, "Start", "play.fill"), snooze]),
            category("lantern.plan.switch", [action(acceptAction, "Switch now", "arrow.right"), snooze]),
            category("lantern.plan.start.anchor", [action(acceptAction, "Start", "play.fill"), skip, notToday]),
            category("lantern.plan.switch.anchor", [action(acceptAction, "Switch now", "arrow.right"),
                                                    skip, notToday]),
            category("lantern.plan.end", [action(acceptAction, "End session", "stop.fill"), snooze]),
            category("lantern.session.end", [action(extendAction, "+5 minutes", "plus"),
                                             action(acceptAction, "End", "stop.fill")]),
            category("lantern.day.end", [action(acceptAction, "End my day", "moon.fill"),
                                         action(snoozeAction, "Keep going", "arrow.forward")]),
            category("lantern.plain", []),
        ]
    }
    #endif
}

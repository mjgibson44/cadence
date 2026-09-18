import Foundation

/// A tick the widget made that the app hasn't absorbed yet.
///
/// An `AppIntent` fired from a widget runs in the **extension's** process. It
/// cannot reach `HabitStore`, whose file lives in the app's own container and
/// whose in-memory copy would overwrite anything written underneath it. So the
/// widget doesn't write the store: it drops a command here, and the app
/// applies it.
///
/// Sessions deliberately do not go through this. "Only the device that changes
/// a session records it to the log" is the invariant that keeps the union
/// merge from double-counting, and a second *process* writing sessions is the
/// same hazard as a second device. Habit completions are already stored per
/// `(date, habitID)` with timestamps, precisely so a stale writer cannot
/// resurrect something unticked — which is exactly what an out-of-process
/// writer needs.
struct WidgetCommand: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var habitId: String
    var dateKey: String
    var completed: Bool
    /// When the user actually tapped, not when the app got round to it.
    var at: Date = Date()
}

/// The queue: one file per command, in a directory of its own.
///
/// A single JSON array would need file coordination — the extension appending
/// while the app drains is a real race. One file per command means every write
/// is a whole-file create and every drain is a delete, so the two processes
/// never touch the same bytes and nothing has to be locked.
enum WidgetCommandQueue {

    static var directory: URL? {
        SharedContainer.directory?.appendingPathComponent("commands", isDirectory: true)
    }

    /// Posted by the extension after a command lands, so a foregrounded app
    /// picks it up without waiting to be relaunched. Darwin notifications
    /// cross the sandbox where `NotificationCenter` does not.
    static let darwinNotification = "com.mjgibson44.cadence.widget-command" as CFString

    // MARK: - Writing (extension)

    static func append(_ command: WidgetCommand) {
        guard let directory,
              let data = try? JSONEncoder().encode(command) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: directory.appendingPathComponent("\(command.id.uuidString).json"),
                        options: .atomic)
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(darwinNotification), nil, nil, true)
    }

    // MARK: - Reading (both)

    /// Everything outstanding, oldest first. The widget reads these to draw a
    /// tick the app hasn't confirmed yet; the app reads them to apply it.
    static func pending() -> [WidgetCommand] {
        guard let directory,
              let files = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil)
        else { return [] }
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { try? Data(contentsOf: $0) }
            .compactMap { try? JSONDecoder().decode(WidgetCommand.self, from: $0) }
            .sorted { $0.at < $1.at }
    }

    // MARK: - Draining (app)

    /// Reads everything outstanding and removes it. The caller must apply
    /// what it gets — anything dropped on the floor here is a tick the user
    /// watched land and then saw undone.
    static func drain() -> [WidgetCommand] {
        let commands = pending()
        guard let directory else { return commands }
        for command in commands {
            try? FileManager.default.removeItem(
                at: directory.appendingPathComponent("\(command.id.uuidString).json"))
        }
        return commands
    }

    /// Calls `handler` on the main queue whenever the extension posts. The
    /// token is retained for the process's lifetime, which is what we want:
    /// the app should hear about this for as long as it is running.
    static func observe(_ handler: @escaping () -> Void) {
        let box = Unmanaged.passRetained(Observer(handler)).toOpaque()
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), box,
            { _, pointer, _, _, _ in
                guard let pointer else { return }
                let observer = Unmanaged<Observer>.fromOpaque(pointer).takeUnretainedValue()
                DispatchQueue.main.async { observer.handler() }
            },
            darwinNotification, nil, .deliverImmediately)
    }

    private final class Observer {
        let handler: () -> Void
        init(_ handler: @escaping () -> Void) { self.handler = handler }
    }
}

extension WidgetSnapshot {

    /// The snapshot with the widget's own un-absorbed ticks laid on top.
    ///
    /// The app is the only writer of the snapshot file and the extension is
    /// the only writer of the queue, so neither has to coordinate with the
    /// other — and a tick the user just made shows immediately instead of
    /// waiting for the app to be opened. When the app does absorb it, the
    /// command disappears and the overlay becomes the truth underneath.
    func applying(_ commands: [WidgetCommand]) -> WidgetSnapshot {
        guard !commands.isEmpty else { return self }
        var copy = self
        let keys = days.map(\.key)
        for command in commands {
            guard let habitIndex = copy.habits.firstIndex(where: { $0.id == command.habitId }),
                  let dayIndex = keys.firstIndex(of: command.dateKey)
            else { continue }
            var habit = copy.habits[habitIndex]
            guard dayIndex < habit.kept.count, habit.kept[dayIndex] != command.completed
            else { continue }
            habit.kept[dayIndex] = command.completed
            // Both end on today, so the same day sits the same distance from
            // the end of each.
            let trailIndex = habit.trail.count - (keys.count - dayIndex)
            if habit.trail.indices.contains(trailIndex) {
                habit.trail[trailIndex] = command.completed
            }
            // Only today moves the streak a widget can show. With the grace
            // day, an unticked today reports the run ending yesterday — so
            // ticking it extends that run by one and unticking undoes it.
            if command.dateKey == copy.todayKey {
                habit.streak = max(0, habit.streak + (command.completed ? 1 : -1))
            }
            copy.habits[habitIndex] = habit
        }
        return copy
    }
}

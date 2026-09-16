import AppIntents
import WidgetKit

// Compiled into two places. In the extension these types are same-module and
// need no import; the render tests build the same views for macOS so every
// family can be put on disk as a PNG, and there they come from the app.
#if WIDGET_RENDER_TESTS
@testable import Cadence
#endif

/// Ticking a habit from the widget.
///
/// This runs in the **extension's** process, which can reach neither
/// `HabitStore` nor the app's container — so it files a command and the app
/// applies it. See `Cadence/Shared/WidgetCommands.swift` for why sessions
/// deliberately don't work this way.
struct ToggleHabitIntent: AppIntent {
    static var title: LocalizedStringResource = "Tick Habit"
    /// Not a Shortcuts action: it is a widget button, and the parameters are
    /// opaque ids that would mean nothing in the Shortcuts editor.
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Habit") var habitId: String
    @Parameter(title: "Day") var dateKey: String
    @Parameter(title: "Completed") var completed: Bool

    init() {}

    init(habitId: String, dateKey: String, completed: Bool) {
        self.habitId = habitId
        self.dateKey = dateKey
        self.completed = completed
    }

    func perform() async throws -> some IntentResult {
        WidgetCommandQueue.append(
            WidgetCommand(habitId: habitId, dateKey: dateKey, completed: completed))
        // WidgetKit reloads after an intent, and the reload reads the queue
        // back on top of the snapshot — so the tick is on screen immediately,
        // before the app has been anywhere near it.
        return .result()
    }
}

/// One habit, as the "Edit Widget" sheet sees it.
struct HabitEntity: AppEntity, Identifiable {
    var id: String
    var name: String
    var icon: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Habit")
    }

    static var defaultQuery = HabitEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

/// Where the picker gets its list.
///
/// **The trap this has to live with:** a query runs in the extension's
/// process, so the habits have to already be in the snapshot before the sheet
/// can offer anything. A widget added before the app has ever published one
/// would show an empty list — which is why `AppState.onAppear` publishes
/// every launch rather than only on change.
struct HabitEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [HabitEntity] {
        all().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [HabitEntity] {
        all()
    }

    private func all() -> [HabitEntity] {
        (WidgetSnapshot.load()?.habits ?? []).map {
            HabitEntity(id: $0.id, name: $0.name, icon: $0.icon)
        }
    }
}

/// The configuration behind every habit widget.
///
/// Leaving it empty is the common case and needs to work well:
/// `HabitStore.enabledHabits` is already sorted by `sortOrder` — the order the
/// user dragged them into on the Habit page — so an unconfigured widget shows
/// the first few in that order. The habits someone put at the top are the ones
/// they care about, which is right more often than any cleverer rule.
struct SelectHabitsIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Choose Habits"
    static var description: IntentDescription {
        IntentDescription("Pick which habits this widget shows. Leave it empty to show the first few from the Habit page.")
    }

    @Parameter(title: "Habits")
    var habits: [HabitEntity]?

    init() {}

    init(habits: [HabitEntity]?) { self.habits = habits }
}

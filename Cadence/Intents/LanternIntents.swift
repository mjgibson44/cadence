import AppIntents
import Foundation

// Siri and Shortcuts. These are App Intents, which run in the app's own
// process — launched in the background if it isn't running — so unlike the
// widget's tick (CadenceWidgets/Intents.swift) they can act on the stores and
// the running session directly, through the one `AppState.live`. Each does
// what a button in the app already does; the doing is in `AppState+Siri`.
//
// No Siri entitlement is needed: that is for the older SiriKit intents. App
// Shortcuts are available to Siri as soon as the app is installed.

// MARK: - Notes

struct AddNoteIntent: AppIntent {
    static var title: LocalizedStringResource = "Add Note"
    static var description: IntentDescription = IntentDescription("Writes something down in Lantern, filed at the time you say it.")

    @Parameter(title: "Note", requestValueDialog: "What would you like to write down?")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$text) to Lantern")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard AppState.live.addNote(text) else {
            throw $text.needsValueError("What would you like to write down?")
        }
        return .result(dialog: "Saved.")
    }
}

// MARK: - Sleep

struct LogSleepIntent: AppIntent {
    static var title: LocalizedStringResource = "Log Sleep"
    static var description: IntentDescription = IntentDescription("Sets last night's bedtime and this morning's wake time.")

    @Parameter(title: "Bedtime", requestValueDialog: "When did you go to bed?")
    var bedtime: Date

    @Parameter(title: "Wake Time", requestValueDialog: "And when did you wake up?")
    var wake: Date

    static var parameterSummary: some ParameterSummary {
        Summary("Slept from \(\.$bedtime) to \(\.$wake)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let entry = AppState.live.logSleep(bedtime: bedtime, wake: wake)
        return .result(dialog: "\(SpokenSleep.summary(of: entry))")
    }
}

struct GoingToBedIntent: AppIntent {
    static var title: LocalizedStringResource = "Going to Bed"
    static var description: IntentDescription = IntentDescription("Sets tonight's bedtime to now.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let entry = AppState.live.noteBedtime()
        let time = entry.bedMinutes.map(TimeFormatting.clockLabel(minutesFromMidnight:)) ?? "now"
        return .result(dialog: "Bedtime set for \(time). Good night.")
    }
}

struct WokeUpIntent: AppIntent {
    static var title: LocalizedStringResource = "Woke Up"
    static var description: IntentDescription = IntentDescription("Sets this morning's wake time to now.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let entry = AppState.live.noteWake()
        return .result(dialog: "\(SpokenSleep.summary(of: entry))")
    }
}

/// What Siri says back about a night: what was stored, which can differ from
/// what was said — times snap to the quarter hour and to the sheet's windows.
enum SpokenSleep {
    static func summary(of entry: SleepEntry) -> String {
        let bed = entry.bedMinutes.map(TimeFormatting.clockLabel(minutesFromMidnight:))
        let wake = entry.wakeMinutes.map(TimeFormatting.clockLabel(minutesFromMidnight:))
        switch (bed, wake) {
        case let (bed?, wake?):
            let length = entry.nightDurationMinutes.map { ", \(duration(minutes: $0))" } ?? ""
            return "Logged bed at \(bed) and up at \(wake)\(length)."
        case let (nil, wake?):
            return "Logged up at \(wake)."
        case let (bed?, nil):
            return "Logged bed at \(bed)."
        case (nil, nil):
            return "Nothing logged."
        }
    }

    /// "8 hours 15 minutes" — the app's "8h 15m" read aloud is letters.
    static func duration(minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        func unit(_ count: Int, _ name: String) -> String {
            "\(count) \(name)\(count == 1 ? "" : "s")"
        }
        switch (hours, rest) {
        case (0, _): return unit(rest, "minute")
        case (_, 0): return unit(hours, "hour")
        default: return "\(unit(hours, "hour")) \(unit(rest, "minute"))"
        }
    }
}

// MARK: - Habits

/// A habit, as Siri and Shortcuts see it. The widget has its own
/// `HabitEntity`, read from the snapshot because it runs out of process;
/// this one reads the store.
struct HabitAppEntity: AppEntity {
    var id: String
    var name: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Habit"
    static var defaultQuery = HabitAppEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct HabitAppEntityQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [HabitAppEntity] {
        await all().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [HabitAppEntity] {
        await all().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }

    func suggestedEntities() async throws -> [HabitAppEntity] {
        await all()
    }

    private func all() async -> [HabitAppEntity] {
        await MainActor.run {
            AppState.live.habitStore.enabledHabits
                .filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
                .map { HabitAppEntity(id: $0.id, name: $0.name) }
        }
    }
}

struct CheckOffHabitIntent: AppIntent {
    static var title: LocalizedStringResource = "Check Off Habit"
    static var description: IntentDescription = IntentDescription("Marks a habit done for today, or not done.")

    @Parameter(title: "Habit", requestValueDialog: "Which habit?")
    var habit: HabitAppEntity

    @Parameter(title: "Done", default: true)
    var done: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Check off \(\.$habit)") {
            \.$done
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppState.live.setHabit(habit.id, done: done)
        let dialog: IntentDialog = done
            ? "Checked off \(habit.name)."
            : "Unchecked \(habit.name)."
        return .result(dialog: dialog)
    }
}

// MARK: - Sessions

/// A session type — Focus, Break, and whatever else has been added.
struct SessionTypeEntity: AppEntity {
    var id: String
    var name: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Session Type"
    static var defaultQuery = SessionTypeEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct SessionTypeEntityQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [SessionTypeEntity] {
        await all().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [SessionTypeEntity] {
        await all().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }

    func suggestedEntities() async throws -> [SessionTypeEntity] {
        await all()
    }

    private func all() async -> [SessionTypeEntity] {
        await MainActor.run {
            AppState.live.sessionTypeStore.types
                .sorted { $0.sortOrder < $1.sortOrder }
                .map { SessionTypeEntity(id: $0.id, name: $0.name) }
        }
    }
}

struct StartSessionIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Session"
    static var description: IntentDescription = IntentDescription("Starts a session, ending whatever is running first.")

    @Parameter(title: "Type", requestValueDialog: "What kind of session?")
    var sessionType: SessionTypeEntity

    /// Left out, the session runs for whatever the New Session panel last had
    /// picked — asking every time would make the common case a conversation.
    @Parameter(title: "Minutes")
    var minutes: Int?

    static var parameterSummary: some ParameterSummary {
        Summary("Start \(\.$sessionType) for \(\.$minutes) minutes")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let state = AppState.live
        let length = minutes ?? state.defaultSessionMinutes
        guard state.startSession(typeId: sessionType.id, minutes: length) else {
            return .result(dialog: "Couldn't start \(sessionType.name).")
        }
        return .result(dialog: "Started \(sessionType.name) for \(SpokenSleep.duration(minutes: length)).")
    }
}

struct EndSessionIntent: AppIntent {
    static var title: LocalizedStringResource = "End Session"
    static var description: IntentDescription = IntentDescription("Ends the running session and logs it.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let state = AppState.live
        guard let session = state.activeSession else {
            return .result(dialog: "Nothing's running.")
        }
        let name = state.sessionTypeStore.displayConfig(for: session.typeId)?.name ?? "Session"
        let minutes = max(0, Int(session.elapsed / 60))
        state.endSession()
        return .result(dialog: "Ended \(name) after \(SpokenSleep.duration(minutes: minutes)).")
    }
}

// MARK: - Phrases

/// What Siri listens for. Every phrase has to name the app; the habit and
/// session-type phrases are spelled out once per habit and type, which is why
/// `AppState` calls `updateAppShortcutParameters()` as those lists change.
struct LanternShortcuts: AppShortcutsProvider {
    @AppShortcutsBuilder
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddNoteIntent(),
            phrases: [
                "Add a note in \(.applicationName)",
                "Add a note to \(.applicationName)",
                "Take a note in \(.applicationName)",
                "Write in \(.applicationName)",
                "New \(.applicationName) note",
            ],
            shortTitle: "Add Note",
            systemImageName: "note.text"
        )
        AppShortcut(
            intent: LogSleepIntent(),
            phrases: [
                "Log my sleep in \(.applicationName)",
                "Log sleep in \(.applicationName)",
                "Add sleep to \(.applicationName)",
            ],
            shortTitle: "Log Sleep",
            systemImageName: "bed.double"
        )
        AppShortcut(
            intent: GoingToBedIntent(),
            phrases: [
                "I'm going to bed in \(.applicationName)",
                "Going to bed in \(.applicationName)",
                "Tell \(.applicationName) I'm going to bed",
            ],
            shortTitle: "Going to Bed",
            systemImageName: "moon.zzz"
        )
        AppShortcut(
            intent: WokeUpIntent(),
            phrases: [
                "I woke up in \(.applicationName)",
                "Tell \(.applicationName) I'm awake",
                "Tell \(.applicationName) I woke up",
            ],
            shortTitle: "Woke Up",
            systemImageName: "sunrise"
        )
        AppShortcut(
            intent: CheckOffHabitIntent(),
            phrases: [
                "Check off \(\.$habit) in \(.applicationName)",
                "Mark \(\.$habit) done in \(.applicationName)",
                "Check off a habit in \(.applicationName)",
            ],
            shortTitle: "Check Off Habit",
            systemImageName: "checkmark.circle"
        )
        AppShortcut(
            intent: StartSessionIntent(),
            phrases: [
                "Start \(\.$sessionType) in \(.applicationName)",
                "Start a \(\.$sessionType) session in \(.applicationName)",
                "Start a session in \(.applicationName)",
            ],
            shortTitle: "Start Session",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: EndSessionIntent(),
            phrases: [
                "End my session in \(.applicationName)",
                "Stop my session in \(.applicationName)",
                "End the \(.applicationName) session",
            ],
            shortTitle: "End Session",
            systemImageName: "stop.fill"
        )
    }
}

import Foundation

/// Legacy struct for decoding old MusicSettings data during migration
private struct CategoryMusicConfig: Codable {
    var enabled: Bool = false
    var playlist: String = ""
}

@Observable
final class SessionTypeStore {
    var types: [SessionTypeConfig] = [] {
        didSet { save() }
    }

    private static let key = "cadence.sessionTypes"
    private static let migrationKey = "cadence.sessionTypesMigrated"

    private static let lunchMigrationKey = "cadence.lunchTypeMigrated"
    private static let breakMigrationKey = "cadence.breakTypeMigrated"
    private static let meetingFocusMigrationKey = "cadence.meetingFocusTypeMigrated"
    private static let meetingFocusSitStandMigrationKey = "cadence.meetingFocusSitStandMigrated"
    private static let focusCursorIconMigrationKey = "cadence.focusCursorIconMigrated"

    init() {
        load()
        migrateLunchType()
        migrateBreakType()
        migrateMeetingFocusType()
        migrateMeetingFocusSitStand()
        migrateFocusCursorIcon()
    }

    // MARK: - Lookup

    func config(for id: String) -> SessionTypeConfig? {
        types.first { $0.id == id }
    }

    var focusTypes: [SessionTypeConfig] {
        types.filter { $0.mode == .focus }.sorted { $0.sortOrder < $1.sortOrder }
    }

    var breakTypes: [SessionTypeConfig] {
        types.filter { $0.mode == .break }.sorted { $0.sortOrder < $1.sortOrder }
    }

    var orderedTypes: [SessionTypeConfig] {
        types.sorted { $0.sortOrder < $1.sortOrder }
    }

    // MARK: - CRUD

    func add(name: String, icon: String, colorName: NamedColor) {
        let maxOrder = types.map(\.sortOrder).max() ?? -1
        let config = SessionTypeConfig(
            id: UUID().uuidString,
            name: name,
            icon: icon,
            colorName: colorName,
            mode: .break,
            sortOrder: maxOrder + 1
        )
        types.append(config)
    }

    func update(_ config: SessionTypeConfig) {
        guard let index = types.firstIndex(where: { $0.id == config.id }) else { return }
        types[index] = config
    }

    func delete(id: String) {
        guard types.count > 1 else { return }
        types.removeAll { $0.id == id }
    }

    // MARK: - Persistence

    private func save() {
        guard let data = try? JSONEncoder().encode(types) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode([SessionTypeConfig].self, from: data),
           !decoded.isEmpty {
            types = decoded
            migrateMusic()
        } else {
            types = SessionTypeConfig.defaultTypes
            migrateMusic()
        }
    }

    /// One-time migration: add Lunch session type if missing
    private func migrateLunchType() {
        guard !UserDefaults.standard.bool(forKey: Self.lunchMigrationKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.lunchMigrationKey)

        guard !types.contains(where: { $0.id == "lunch" }) else { return }
        let maxOrder = types.map(\.sortOrder).max() ?? -1
        types.append(SessionTypeConfig(
            id: "lunch",
            name: "Lunch",
            icon: "fork.knife",
            colorName: .yellow,
            mode: .break,
            dailyGoalMinutes: 60,
            sortOrder: maxOrder + 1
        ))
    }

    /// One-time migration: add the open-ended Break session type if missing.
    private func migrateBreakType() {
        guard !UserDefaults.standard.bool(forKey: Self.breakMigrationKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.breakMigrationKey)

        guard !types.contains(where: { $0.id == "break" }) else { return }
        let maxOrder = types.map(\.sortOrder).max() ?? -1
        types.append(SessionTypeConfig(
            id: "break",
            name: "Break",
            icon: "pause.fill",
            colorName: .brown,
            mode: .break,
            dailyGoalMinutes: 0,
            sortOrder: maxOrder + 1
        ))
    }

    /// One-time migration: add the Meeting Focus session type if missing.
    private func migrateMeetingFocusType() {
        guard !UserDefaults.standard.bool(forKey: Self.meetingFocusMigrationKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.meetingFocusMigrationKey)

        guard !types.contains(where: { $0.id == "meeting_focus" }) else { return }
        // Slot it right after Focus so it reads as a focus variant.
        let focusOrder = types.first(where: { $0.id == "focus" })?.sortOrder ?? 0
        for index in types.indices where types[index].sortOrder > focusOrder {
            types[index].sortOrder += 1
        }
        types.append(SessionTypeConfig(
            id: "meeting_focus",
            name: "Meeting Focus",
            icon: "video.fill",
            colorName: .cyan,
            mode: .focus,
            sitStandEnabled: true,
            dailyGoalMinutes: 0,
            sortOrder: focusOrder + 1
        ))
    }

    /// One-time migration: Meeting Focus tracks sit/stand like Focus. Corrects
    /// the type for anyone who got an earlier version where it was disabled.
    private func migrateMeetingFocusSitStand() {
        guard !UserDefaults.standard.bool(forKey: Self.meetingFocusSitStandMigrationKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.meetingFocusSitStandMigrationKey)

        if let index = types.firstIndex(where: { $0.id == "meeting_focus" }), !types[index].sitStandEnabled {
            types[index].sitStandEnabled = true
        }
    }

    /// One-time migration: the Focus icon changed from a display to a cursor.
    private func migrateFocusCursorIcon() {
        guard !UserDefaults.standard.bool(forKey: Self.focusCursorIconMigrationKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.focusCursorIconMigrationKey)

        if let index = types.firstIndex(where: { $0.id == "focus" }), types[index].icon == "display" {
            types[index].icon = "cursorarrow"
        }
    }

    /// One-time migration: pull existing MusicSettings into SessionTypeConfig
    private func migrateMusic() {
        guard !UserDefaults.standard.bool(forKey: Self.migrationKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.migrationKey)

        guard let data = UserDefaults.standard.data(forKey: "musicSettings"),
              let configs = try? JSONDecoder().decode([String: CategoryMusicConfig].self, from: data)
        else { return }

        for (key, music) in configs {
            if let index = types.firstIndex(where: { $0.id == key }) {
                types[index].musicEnabled = music.enabled
                types[index].musicPlaylist = music.playlist
            }
        }
    }
}

import Foundation

@Observable
final class SessionTypeStore {

    /// Fired after any local edit so sync can publish it. Set by SyncService.
    var onChange: (() -> Void)?

    /// Derived view over `records`, rebuilt on every change. Assigning it
    /// stamps each changed type, so existing call sites keep working.
    var types: [SessionTypeConfig] = [] {
        didSet {
            guard !isRebuilding else { return }
            for type in types where records[type.id]?.resolved != type {
                records[type.id] = Mergeable(type)
            }
            for id in records.keys where !types.contains(where: { $0.id == id }) {
                if records[id]?.resolved != nil { records[id] = .tombstone() }
            }
            save()
        }
    }

    /// The mergeable source of truth: one timestamped record per type.
    private var records: MergeableMap<SessionTypeConfig> = [:]
    private var isRebuilding = false

    /// False in unit tests so they never touch the real on-disk data — the
    /// test host shares the app's UserDefaults domain.
    private let persisted: Bool

    /// New key for the four-mode redesign. Installs from then until Eat
    /// arrived started with Needs and Media; they keep them, and only a fresh
    /// install starts from today's `defaultTypes`.
    private static let key = "cadence.sessionTypes.v2"

    private static let newTypeColorCycle: [NamedColor] = [.teal, .pink, .indigo, .mint, .cyan, .brown]

    /// Break shipped with the pause icon before the coffee cup existed.
    /// One-shot flag: a Break still on the old default follows it to the new
    /// one, but nobody who picks pause back afterwards gets overridden again.
    private static let breakCoffeeMigrationKey = "cadence.breakIcon.coffee"

    init(persisted: Bool = true) {
        self.persisted = persisted
        if persisted {
            load()
            migrateBreakIconToCoffee()
        } else {
            seedDefaults()
        }
    }

    // MARK: - Lookup

    func config(for id: String) -> SessionTypeConfig? {
        types.first { $0.id == id }
    }

    /// Config for a session-log typeId, following the legacy-id mapping so
    /// pre-redesign history still gets a name and color.
    func displayConfig(for id: String) -> SessionTypeConfig? {
        config(for: SessionTypeConfig.canonicalTypeId(id))
    }

    /// A day as the app counts and draws it: without the sessions of a type
    /// since deleted, which have no name or colour left to show them by and
    /// shouldn't swell a total as a grey nothing. Notes stay — they belong to
    /// the day, not to a type. Hidden, not erased: the log keeps them, so a
    /// type restored brings its history back.
    func shown(_ stats: DailyStats) -> DailyStats {
        var stats = stats
        stats.sessionLog.removeAll { !$0.isNote && displayConfig(for: $0.category) == nil }
        return stats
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

    func addType() {
        let maxOrder = types.map(\.sortOrder).max() ?? -1
        let color = Self.newTypeColorCycle[types.count % Self.newTypeColorCycle.count]
        types.append(SessionTypeConfig(
            id: UUID().uuidString,
            name: "New Type",
            icon: "face.smiling",
            colorName: color,
            mode: .break,
            sortOrder: maxOrder + 1
        ))
    }

    func update(_ config: SessionTypeConfig) {
        guard let index = types.firstIndex(where: { $0.id == config.id }) else { return }
        types[index] = config
    }

    func delete(id: String) {
        guard types.count > 1 else { return }
        types.removeAll { $0.id == id }
    }

    /// The types the app ships with, as they shipped: added types go, and the
    /// stock ones get their names, colours and switches back. Stamped now
    /// rather than backdated like a fresh install's, so the reset reaches the
    /// other devices instead of losing to their older edits.
    func resetToDefaults() {
        types = SessionTypeConfig.defaultTypes
    }

    /// The types whose removal is worth a second ask: suggestions alternate
    /// between them, and the planner fills the day with them.
    static let coreTypeIds: Set<String> = ["focus", "break"]

    // MARK: - Persistence

    /// On-disk shape: one timestamped record per type so two devices merge per
    /// type rather than one clobbering the other's whole list.
    private struct Snapshot: Codable {
        var version: Int = 2
        var types: MergeableMap<SessionTypeConfig> = [:]
    }

    private func rebuild() {
        isRebuilding = true
        types = records.values.compactMap(\.resolved).sorted { $0.sortOrder < $1.sortOrder }
        isRebuilding = false
    }

    /// Back to the shipped defaults, in memory and on disk.
    func clearAll() {
        records = [:]
        seedDefaults()
        save()
    }

    private func save() {
        defer { onChange?() }
        guard persisted else { return }
        let cutoff = Calendar.current.date(byAdding: .day, value: -90, to: Date()) ?? Date.distantPast
        records = Merge.compacted(records, olderThan: cutoff)
        guard let data = try? JSONEncoder().encode(Snapshot(types: records)) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.key) else {
            seedDefaults()
            return
        }
        if let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
           snapshot.version >= 2, !snapshot.types.isEmpty {
            records = snapshot.types
            rebuild()
            return
        }
        // Legacy v1: a bare array. Backdate the records so a device that has
        // already edited a type elsewhere wins the merge.
        if let legacy = try? JSONDecoder().decode([SessionTypeConfig].self, from: data),
           !legacy.isEmpty {
            let backdated = Date(timeIntervalSince1970: 0)
            for type in legacy {
                records[type.id] = Mergeable(type, modified: backdated)
            }
            rebuild()
            save()
            return
        }
        seedDefaults()
    }

    private func migrateBreakIconToCoffee() {
        guard !UserDefaults.standard.bool(forKey: Self.breakCoffeeMigrationKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.breakCoffeeMigrationKey)
        if var breakType = config(for: "break"), breakType.icon == "pause.fill" {
            breakType.icon = "cup.and.saucer.fill"
            update(breakType)
        }
    }

    private func seedDefaults() {
        // Defaults are backdated too: if another device has already customised
        // these ids, its edits must win over a fresh install's stock copy.
        let backdated = Date(timeIntervalSince1970: 0)
        for type in SessionTypeConfig.defaultTypes {
            records[type.id] = Mergeable(type, modified: backdated)
        }
        rebuild()
    }

    /// This device's records, for upload.
    func syncPayload() -> Data? {
        try? JSONEncoder().encode(Snapshot(types: records))
    }

    /// Merges another device's types in (last-write-wins per type).
    func merge(remoteData: Data) {
        guard let remote = try? JSONDecoder().decode(Snapshot.self, from: remoteData) else { return }
        records = Merge.maps(local: records, remote: remote.types)
        rebuild()
        save()
    }
}

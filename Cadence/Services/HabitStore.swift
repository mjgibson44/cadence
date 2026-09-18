import Foundation

/// Habits plus their per-day completions. Persisted to Application Support
/// (with a UserDefaults copy for resilience), mirroring StatsStore.
@Observable
final class HabitStore {

    /// Fired after any local edit so sync can publish it. Set by SyncService.
    var onChange: (() -> Void)?
    /// Derived views over `records`, rebuilt on every change.
    private(set) var habits: [Habit] = []
    /// dateKey (yyyy-MM-dd) → completed habit ids.
    private(set) var completions: [String: Set<String>] = [:]

    /// The mergeable source of truth.
    private var records = Snapshot()

    private static let habitsKey = "cadence.habits"

    /// False in unit tests so they never touch the real on-disk data.
    private let persisted: Bool

    var enabledHabits: [Habit] {
        habits.filter(\.enabled).sorted { $0.sortOrder < $1.sortOrder }
    }

    var earliestCompletionDate: Date? {
        completions.filter { !$0.value.isEmpty }.keys.compactMap(DayRows.date(for:)).min()
    }

    /// Shipped on a fresh install so the Habit page has something to show
    /// and explains itself; all editable in Settings.
    ///
    /// The ids are fixed rather than generated, exactly like the session-type
    /// defaults. Records merge by id, so random ids meant two devices seeding
    /// the same three habits produced six.
    static let starterHabits: [(id: String, name: String, icon: String, color: NamedColor)] = [
        ("starter.sleep", "Sleep 8 hours", "face.smiling", .green),
        ("starter.movement", "Movement", "bolt.fill", .red),
        ("starter.brush-teeth", "Brush teeth at night", "face.smiling", .green),
    ]

    /// The timestamp every seeded starter carries. Nothing else writes it —
    /// every other path stamps `Date()` — so this date alone identifies a
    /// record as stock content the user has never edited.
    private static let seedStamp = Date(timeIntervalSince1970: 0)

    init(persisted: Bool = true) {
        self.persisted = persisted
        guard persisted else { return }
        load()
        // Nothing stored at all — a first run, not a user who deleted them.
        if records.habits.isEmpty && records.completions.isEmpty {
            seedStarterHabits()
        }
    }

    /// Internal rather than private so tests can seed without touching the
    /// real on-disk data.
    func seedStarterHabits() {
        for (index, starter) in Self.starterHabits.enumerated() {
            let habit = Habit(id: starter.id, name: starter.name, icon: starter.icon,
                              colorName: starter.color, sortOrder: index)
            // Backdated so a device that syncs in an edited copy of the same
            // starter wins, and so `isUntouchedStarter` can recognise stock
            // content later.
            records.habits[habit.id] = Mergeable(habit, modified: Self.seedStamp)
        }
        rebuild()
        save()
    }

    /// True when `id` is stock starter content the user has never touched.
    /// Renaming, recolouring, reordering or ticking it all restamp the record
    /// with `Date()`, so the epoch stamp plus the absence of any completion
    /// means "shipped, never used".
    private func isUntouchedStarter(_ id: String) -> Bool {
        guard let record = records.habits[id], !record.isDeleted,
              record.modified == Self.seedStamp else { return false }
        return !records.completions.contains { key, value in
            key.hasSuffix("|\(id)") && !value.isDeleted
        }
    }

    /// Deletes the shipped starters once the account turns out to already
    /// have real habits.
    ///
    /// A fresh install cannot know whether the account is new: it seeds
    /// starters before iCloud has answered, and the answer can take seconds —
    /// or days, if the device is offline. So the starters are placeholders.
    /// The moment a merge brings in habits that aren't stock content, any
    /// starter the user never touched is tombstoned rather than left sitting
    /// alongside them. Without this, every new device silently added three
    /// habits to an established list.
    ///
    /// Tombstones (not bare removals) because the other devices need to drop
    /// their copies too, including legacy starters seeded with random ids.
    private func deleteUntouchedStarters() {
        for id in records.habits.keys.filter(isUntouchedStarter) {
            records.habits[id] = .tombstone()
        }
    }

    // MARK: - Completions

    func isCompleted(_ habitId: String, on dateKey: String) -> Bool {
        completions[dateKey]?.contains(habitId) ?? false
    }

    func setCompleted(_ completed: Bool, habitId: String, on dateKey: String) {
        // Recorded either way — `false` is a value, not an absence — so the
        // change survives a merge with a device that still thinks it's ticked.
        records.completions[Self.completionKey(dateKey: dateKey, habitId: habitId)] = Mergeable(completed)
        rebuild()
        save()
    }

    func completedCount(on dateKey: String) -> Int {
        let ids = Set(enabledHabits.map(\.id))
        return completions[dateKey]?.intersection(ids).count ?? 0
    }

    /// Consecutive completed days ending at `date`. If `date` itself isn't
    /// completed yet the streak counts from the day before — today shouldn't
    /// break a streak before it's over.
    func streak(for habitId: String, asOf date: Date = Date()) -> Int {
        let calendar = Calendar.current
        var day = calendar.startOfDay(for: date)
        if !isCompleted(habitId, on: DayRows.key(for: day)) {
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return streak(for: habitId, endingOn: day)
    }

    /// What the streak stood at once `date` was over: the run of completed
    /// days ending on it, and zero if the habit wasn't kept that day.
    ///
    /// No grace day, unlike `streak(for:asOf:)` — that grace exists because
    /// today isn't finished yet, and a day in the past is. Asking a past
    /// Sunday what the streak was should say it had lapsed, not report the
    /// Saturday's run as though it survived.
    func streak(for habitId: String, endingOn date: Date) -> Int {
        let calendar = Calendar.current
        var day = calendar.startOfDay(for: date)
        var count = 0
        while isCompleted(habitId, on: DayRows.key(for: day)) {
            count += 1
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return count
    }

    // MARK: - Habit CRUD

    /// Adds a habit at the end of the list, or directly below `targetId`
    /// (Enter mid-list inserts there, not at the bottom). Returns the new
    /// habit's id so callers can move keyboard focus to it.
    @discardableResult
    func add(name: String, after targetId: String? = nil) -> String {
        var ordered = habits.sorted { $0.sortOrder < $1.sortOrder }
        let habit = Habit(name: name, sortOrder: 0)
        if let targetId, let index = ordered.firstIndex(where: { $0.id == targetId }) {
            ordered.insert(habit, at: index + 1)
        } else {
            ordered.append(habit)
        }
        for index in ordered.indices {
            ordered[index].sortOrder = index
        }
        writeHabits(ordered)
        return habit.id
    }

    /// Persists a reordered/renumbered list, stamping each changed habit.
    private func writeHabits(_ list: [Habit]) {
        for habit in list where records.habits[habit.id]?.resolved != habit {
            records.habits[habit.id] = Mergeable(habit)
        }
        rebuild()
        save()
    }

    /// Drops habits left with blank names (abandoned mid-entry in Settings).
    func pruneEmptyNames() {
        let empty = habits.filter { $0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        for habit in empty {
            delete(id: habit.id)
        }
    }

    /// Moves the habit `id` to the list position of `targetId`, renumbering
    /// every sortOrder to match. Settings no longer offers reordering; this
    /// stays for the sortOrder merge tests.
    func move(id: String, to targetId: String) {
        var ordered = habits.sorted { $0.sortOrder < $1.sortOrder }
        guard let from = ordered.firstIndex(where: { $0.id == id }),
              let to = ordered.firstIndex(where: { $0.id == targetId }),
              from != to else { return }
        ordered.insert(ordered.remove(at: from), at: to)
        for index in ordered.indices {
            ordered[index].sortOrder = index
        }
        writeHabits(ordered)
    }

    func update(_ habit: Habit) {
        guard records.habits[habit.id]?.resolved != nil else { return }
        records.habits[habit.id] = Mergeable(habit)
        rebuild()
        save()
    }

    func delete(id: String) {
        // Tombstone, not removal, so another device can't resurrect it.
        records.habits[id] = .tombstone()
        for key in records.completions.keys where key.hasSuffix("|\(id)") {
            records.completions[key] = .tombstone()
        }
        rebuild()
        save()
    }

    // MARK: - Persistence

    /// On-disk shape: every habit and every (day, habit) completion is its own
    /// timestamped record, so two devices can merge per key. The previous
    /// whole-blob format is migrated on first load.
    private struct Snapshot: Codable, Equatable {
        var version: Int = 2
        var habits: MergeableMap<Habit> = [:]
        /// Key is "yyyy-MM-dd|habitID".
        var completions: MergeableMap<Bool> = [:]
    }

    /// Legacy v1 blob, kept only to migrate existing installs.
    private struct LegacySnapshot: Codable {
        var habits: [Habit]
        var completions: [String: Set<String>]
    }

    static func completionKey(dateKey: String, habitId: String) -> String {
        "\(dateKey)|\(habitId)"
    }

    private static var fileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Cadence", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("habits.json")
    }

    /// Rebuilds the in-memory views (`habits`, `completions`) from records.
    private func rebuild() {
        habits = records.habits.values.compactMap(\.resolved).sorted { $0.sortOrder < $1.sortOrder }
        var byDay: [String: Set<String>] = [:]
        for (key, record) in records.completions {
            // Only `true` lands in the day set; `false` is a real record, not
            // an absence, so a stale device can't resurrect a cleared tick.
            guard record.resolved == true else { continue }
            let parts = key.split(separator: "|", maxSplits: 1)
            guard parts.count == 2 else { continue }
            byDay[String(parts[0]), default: []].insert(String(parts[1]))
        }
        completions = byDay
    }

    /// Empties the store in memory as well as on disk. Without this, a reset
    /// only deletes the files — the next save writes everything straight back
    /// out of memory.
    func clearAll() {
        records = Snapshot()
        rebuild()
        save()
    }

    private func save() {
        defer { onChange?() }
        guard persisted else { return }
        // Tombstones only need to outlive any plausible offline gap.
        let cutoff = Calendar.current.date(byAdding: .day, value: -90, to: Date()) ?? Date.distantPast
        records.habits = Merge.compacted(records.habits, olderThan: cutoff)
        records.completions = Merge.compacted(records.completions, olderThan: cutoff)
        guard let data = try? JSONEncoder().encode(records) else { return }
        UserDefaults.standard.set(data, forKey: Self.habitsKey)
        try? data.write(to: Self.fileURL, options: .atomic)
    }

    private func load() {
        let data = (try? Data(contentsOf: Self.fileURL))
            ?? UserDefaults.standard.data(forKey: Self.habitsKey)
        guard let data else { return }
        if let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data), snapshot.version >= 2 {
            records = snapshot
            rebuild()
            return
        }
        if let legacy = try? JSONDecoder().decode(LegacySnapshot.self, from: data) {
            migrate(legacy)
        }
    }

    /// Stamps the existing blob into records. Timestamps are backdated to the
    /// day each completion belongs to, so a genuinely newer edit on another
    /// device wins over migrated history.
    private func migrate(_ legacy: LegacySnapshot) {
        var snapshot = Snapshot()
        let migrationTime = Date()
        for habit in legacy.habits {
            snapshot.habits[habit.id] = Mergeable(habit, modified: migrationTime)
        }
        for (dateKey, ids) in legacy.completions {
            let stamp = DayRows.date(for: dateKey) ?? migrationTime
            for id in ids {
                snapshot.completions[Self.completionKey(dateKey: dateKey, habitId: id)] =
                    Mergeable(true, modified: stamp)
            }
        }
        records = snapshot
        rebuild()
        save()
    }

    /// This device's records, for upload.
    func syncPayload() -> Data? {
        try? JSONEncoder().encode(records)
    }

    /// Merges another device's file in (last-write-wins per key). Returns true
    /// when this device's own records changed, so the caller can publish them
    /// — a merge that only absorbs the other device's data has nothing new to
    /// say, but one that tombstones starters does.
    ///
    /// Compared semantically rather than by re-encoding: dictionary key order
    /// isn't stable across encodes, so comparing payload bytes would report a
    /// change every time and the two devices would push at each other
    /// indefinitely.
    @discardableResult
    func merge(remoteData: Data) -> Bool {
        guard let remote = try? JSONDecoder().decode(Snapshot.self, from: remoteData) else { return false }
        // Did the other device send habits of its own, or only its own copy of
        // the same shipped starters? Just the former means the account is
        // already in use, and this device's placeholders aren't wanted.
        let remoteHasRealHabits = remote.habits.values.contains {
            !$0.isDeleted && $0.modified != Self.seedStamp
        }
        let before = records
        records.habits = Merge.maps(local: records.habits, remote: remote.habits)
        records.completions = Merge.maps(local: records.completions, remote: remote.completions)
        // After the merge, so a starter the other device has since edited or
        // ticked counts as touched and survives.
        if remoteHasRealHabits { deleteUntouchedStarters() }
        guard records != before else { return false }
        rebuild()
        save()
        return true
    }
}

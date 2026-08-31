import Foundation

@Observable
final class SleepStore {

    /// Fired after any local edit so sync can publish it. Set by SyncService.
    var onChange: (() -> Void)?
    /// dateKey (yyyy-MM-dd of the wake morning) → entry. Derived view over
    /// `records`, rebuilt on every change.
    private(set) var entries: [String: SleepEntry] = [:]

    /// The mergeable source of truth: one timestamped record per night.
    private var records: MergeableMap<SleepEntry> = [:]

    private static let defaultsKey = "cadence.sleepEntries"

    /// False in unit tests / previews so they never touch the real data.
    private let persisted: Bool

    var earliestDate: Date? {
        entries.keys.compactMap(DayRows.date(for:)).min()
    }

    init(persisted: Bool = true) {
        self.persisted = persisted
        if persisted { load() }
    }

    func entry(for dateKey: String) -> SleepEntry? {
        entries[dateKey]
    }

    /// Sleep during calendar day `dateKey`, in minutes from that midnight:
    /// the morning tail of the day's own entry, plus the evening head that
    /// the NEXT day's entry contributes retroactively (last night's bedtime
    /// belongs to yesterday's grid). Today's evening therefore stays empty
    /// until tomorrow's entry is recorded.
    func intervals(forDayKey dateKey: String) -> [(startMinute: Int, endMinute: Int)] {
        var result: [(startMinute: Int, endMinute: Int)] = []
        if let entry = entries[dateKey], let wake = entry.wakeMinutes {
            // Bed the evening before (negative) means asleep since midnight.
            let start = max(0, entry.bedMinutes ?? 0)
            if wake > start { result.append((start, wake)) }
        }
        if let date = DayRows.date(for: dateKey),
           let nextDay = Calendar.current.date(byAdding: .day, value: 1, to: date),
           let next = entries[DayRows.key(for: nextDay)],
           let bed = next.bedMinutes, bed < 0 {
            result.append((24 * 60 + bed, 24 * 60))
        }
        return result
    }

    /// The bedtime the NEXT day's entry credits back to the end of this day,
    /// in minutes from this day's midnight (10:30pm → 1350), with the key of
    /// the morning entry that recorded it — so the day list can show the
    /// night closing and tapping it edits the entry it came from. Nil until
    /// the following morning is logged, or when bed fell after midnight.
    func retroBedtime(forDayKey dateKey: String) -> (minutes: Int, entryDayKey: String)? {
        guard let date = DayRows.date(for: dateKey),
              let nextDay = Calendar.current.date(byAdding: .day, value: 1, to: date) else { return nil }
        let nextKey = DayRows.key(for: nextDay)
        guard let bed = entries[nextKey]?.bedMinutes, bed < 0 else { return nil }
        return (24 * 60 + bed, nextKey)
    }

    func minutes(forDayKey dateKey: String) -> Int {
        intervals(forDayKey: dateKey).reduce(0) { $0 + ($1.endMinute - $1.startMinute) }
    }

    /// The full night credited to `dateKey`: last night's bedtime through that
    /// morning's wake (the Week view's sleep column).
    func nightDuration(forDayKey dateKey: String) -> Int? {
        entries[dateKey]?.nightDurationMinutes
    }

    func setEntry(_ entry: SleepEntry) {
        // Clearing everything is a delete, recorded as a tombstone so a stale
        // device can't bring the old night back on merge.
        if entry.isEmpty {
            records[entry.dateKey] = .tombstone()
        } else {
            records[entry.dateKey] = Mergeable(entry)
        }
        rebuild()
        save()
    }

    // MARK: - Persistence

    private static var fileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Cadence", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("sleep.json")
    }

    private struct Snapshot: Codable {
        var version: Int = 2
        var nights: MergeableMap<SleepEntry> = [:]
    }

    private func rebuild() {
        entries = records.compactMapValues(\.resolved)
    }

    /// Empties the store in memory as well as on disk.
    func clearAll() {
        records = [:]
        rebuild()
        save()
    }

    private func save() {
        defer { onChange?() }
        guard persisted else { return }
        let cutoff = Calendar.current.date(byAdding: .day, value: -90, to: Date()) ?? Date.distantPast
        records = Merge.compacted(records, olderThan: cutoff)
        guard let data = try? JSONEncoder().encode(Snapshot(nights: records)) else { return }
        UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        try? data.write(to: Self.fileURL, options: .atomic)
    }

    private func load() {
        let data = (try? Data(contentsOf: Self.fileURL))
            ?? UserDefaults.standard.data(forKey: Self.defaultsKey)
        guard let data else { return }
        if let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data), snapshot.version >= 2 {
            records = snapshot.nights
            rebuild()
            return
        }
        // Legacy v1: a bare dateKey → entry map. Backdate each record to the
        // night it describes so newer edits elsewhere win.
        if let legacy = try? JSONDecoder().decode([String: SleepEntry].self, from: data) {
            for (key, entry) in legacy {
                records[key] = Mergeable(entry, modified: DayRows.date(for: key) ?? Date())
            }
            rebuild()
            save()
        }
    }

    /// This device's records, for upload.
    func syncPayload() -> Data? {
        try? JSONEncoder().encode(Snapshot(nights: records))
    }

    /// Merges another device's file in (last-write-wins per night).
    func merge(remoteData: Data) {
        guard let remote = try? JSONDecoder().decode(Snapshot.self, from: remoteData) else { return }
        records = Merge.maps(local: records, remote: remote.nights)
        rebuild()
        save()
    }
}

import Foundation

/// What each day was — home or office, usual or not. One timestamped record
/// per day, synced like sleep: it describes you rather than this machine, and
/// the Mac that learns from it and the phone you might mark a day on have to
/// agree.
@Observable
final class DayContextStore {

    /// Fired after any local edit so sync can publish it. Set by SyncService.
    var onChange: (() -> Void)?
    /// dateKey → context. Derived view over `records`, rebuilt on every change.
    private(set) var contexts: [String: DayContext] = [:]

    private var records: MergeableMap<DayContext> = [:]

    /// False in unit tests / previews so they never touch the real data.
    private let persisted: Bool

    init(persisted: Bool = true) {
        self.persisted = persisted
        if persisted { load() }
    }

    func context(for dateKey: String) -> DayContext {
        contexts[dateKey] ?? DayContext(dateKey: dateKey)
    }

    func setDayType(_ dayType: DayType?, for dateKey: String) {
        var context = context(for: dateKey)
        context.dayType = dayType
        set(context)
    }

    func setUnusual(_ isUnusual: Bool, for dateKey: String) {
        var context = context(for: dateKey)
        context.isUnusual = isUnusual
        set(context)
    }

    /// Started from the morning sheet, as the kind of day chosen there, to
    /// finish when it said — nil for the ideal day's end. A "different" day
    /// is a home day marked unusual.
    func markStarted(_ dayType: DayType, isUnusual: Bool, endMinute: Int? = nil,
                     setup: DaySetup? = nil, at date: Date, for dateKey: String) {
        var context = context(for: dateKey)
        context.dayType = dayType
        context.isUnusual = isUnusual
        context.endMinute = endMinute
        context.setup = setup
        // Changing your mind later in the day keeps the day's real start.
        context.startedAt = context.startedAt ?? date
        context.skippedMorning = false
        set(context)
    }

    /// Ended for the day, or — with nil — resumed.
    func markEnded(_ date: Date?, for dateKey: String) {
        var context = context(for: dateKey)
        context.endedAt = date
        set(context)
    }

    /// "Not today" on one of the ideal day's anchors.
    func dropAnchors(_ ids: [String], for dateKey: String) {
        var context = context(for: dateKey)
        let added = ids.filter { !context.droppedAnchors.contains($0) }
        guard !added.isEmpty else { return }
        context.droppedAnchors += added
        set(context)
    }

    func markMorningSkipped(for dateKey: String) {
        var context = context(for: dateKey)
        context.skippedMorning = true
        set(context)
    }

    /// Days that were started, as what — for guessing what today is. Unusual
    /// days say nothing about the pattern, so they're left out.
    func startedDays() -> [DayTypeInference.PastDay] {
        contexts.values.compactMap { context in
            guard context.startedAt != nil, !context.isUnusual,
                  let type = context.dayType, let date = DayRows.date(for: context.dateKey) else { return nil }
            return DayTypeInference.PastDay(date: date, dayType: type)
        }
    }

    private func set(_ context: DayContext) {
        // Back to saying nothing is a delete, kept as a tombstone so another
        // device's older copy can't bring the old answer back.
        records[context.dateKey] = context.isEmpty ? .tombstone() : Mergeable(context)
        rebuild()
        save()
    }

    /// Empties the store in memory as well as on disk.
    func clearAll() {
        records = [:]
        rebuild()
        save()
    }

    // MARK: - Persistence

    private static var fileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Cadence", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("dayContexts.json")
    }

    private struct Snapshot: Codable {
        var version: Int = 1
        var days: MergeableMap<DayContext> = [:]
    }

    private func rebuild() {
        contexts = records.compactMapValues(\.resolved)
    }

    private func save() {
        defer { onChange?() }
        guard persisted else { return }
        let cutoff = Calendar.current.date(byAdding: .day, value: -90, to: Date()) ?? Date.distantPast
        records = Merge.compacted(records, olderThan: cutoff)
        guard let data = try? JSONEncoder().encode(Snapshot(days: records)) else { return }
        try? data.write(to: Self.fileURL, options: .atomic)
    }

    private func load() {
        guard let data = try? Data(contentsOf: Self.fileURL),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
        records = snapshot.days
        rebuild()
    }

    /// This device's records, for upload.
    func syncPayload() -> Data? {
        try? JSONEncoder().encode(Snapshot(days: records))
    }

    /// Merges another device's records in (last-write-wins per day).
    func merge(remoteData: Data) {
        guard let remote = try? JSONDecoder().decode(Snapshot.self, from: remoteData) else { return }
        records = Merge.maps(local: records, remote: remote.days)
        rebuild()
        save()
    }
}

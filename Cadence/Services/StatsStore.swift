import Foundation
import os

@Observable
final class StatsStore {

    private static let log = Logger(subsystem: "com.mjgibson44.cadence", category: "stats")

    /// Fired after any local edit so sync can publish it. Set by SyncService.
    var onChange: (() -> Void)?
    private(set) var today: DailyStats
    private(set) var allDays: [DailyStats] = []

    var lifetime: DailyStats {
        allDays.reduce(DailyStats(date: "lifetime")) { result, day in
            var merged = result
            merged.focusSessionsCompleted += day.focusSessionsCompleted
            merged.breakSessionsCompleted += day.breakSessionsCompleted
            merged.totalFocusSeconds += day.totalFocusSeconds
            merged.totalBreakSeconds += day.totalBreakSeconds
            merged.totalMeetingSeconds += day.totalMeetingSeconds
            merged.totalStandingSeconds += day.totalStandingSeconds
            merged.activeBreakSeconds += day.activeBreakSeconds
            merged.stretchBreakSeconds += day.stretchBreakSeconds
            merged.relaxBreakSeconds += day.relaxBreakSeconds
            merged.sessionLog += day.sessionLog
            return merged
        }
    }

    /// False in unit tests / previews so they never touch the real data.
    private let persisted: Bool

    /// Deleted entries' ids → when they were deleted. Sessions sync as a
    /// union, and the payload is rebuilt from the log on every push — so a
    /// deletion has to keep a tombstone here or the other device's live copy
    /// would resurrect the entry on the next merge.
    private var deletedSessions: [String: Date] = [:]
    private static let deletedSessionsKey = "cadence.deletedSessions"

    init(persisted: Bool = true) {
        self.persisted = persisted
        if persisted {
            let (days, todayStats) = Self.loadAll()
            allDays = days
            today = todayStats
            if let data = UserDefaults.standard.data(forKey: Self.deletedSessionsKey),
               let tombstones = try? JSONDecoder().decode([String: Date].self, from: data) {
                deletedSessions = tombstones
            }
        } else {
            today = DailyStats.empty()
            allDays = [today]
        }
    }

    /// Test/preview support: replace history wholesale (no-op persistence
    /// unless this store is persisted).
    func seed(days: [DailyStats]) {
        allDays = days
        today = days.first(where: { $0.date == DailyStats.todayKey() }) ?? DailyStats.empty()
        updateTodayInAllDays()
    }

    /// Returns the logged entry so the caller can prompt for a reflection
    /// against it.
    @discardableResult
    func recordFocusSession(durationSeconds: TimeInterval, standingSeconds: TimeInterval, typeId: String, startDate: Date) -> SessionEntry {
        ensureToday()
        let entry = today.recordFocusSession(durationSeconds: durationSeconds, standingSeconds: standingSeconds, typeId: typeId, startDate: startDate)
        save()
        return entry
    }

    @discardableResult
    func recordBreakSession(durationSeconds: TimeInterval, typeId: String, startDate: Date) -> SessionEntry {
        ensureToday()
        let entry = today.recordBreakSession(durationSeconds: durationSeconds, typeId: typeId, startDate: startDate)
        save()
        return entry
    }

    /// Files a standalone entry — a thought with no session behind it —
    /// against today.
    @discardableResult
    func recordNote(_ reflection: SessionReflection, at date: Date = Date()) -> SessionEntry {
        ensureToday()
        let entry = today.recordNote(reflection, at: date)
        save()
        return entry
    }

    /// Attaches a reflection to an already-logged session, wherever it lives.
    /// Searches every day rather than just today so a session that ended just
    /// before midnight can still be reflected on afterwards.
    func setReflection(_ reflection: SessionReflection?, forEntry id: UUID) {
        var changed = today.setReflection(reflection, forEntry: id)
        for index in allDays.indices where allDays[index].date != today.date {
            if allDays[index].setReflection(reflection, forEntry: id) { changed = true }
        }
        guard changed else { return }
        save()
    }

    /// Deletes a logged entry wherever it lives, reversing its share of the
    /// day's totals and leaving a tombstone so sync buries it on every
    /// device instead of resurrecting it.
    func deleteEntry(id: UUID, sessionTypeStore: SessionTypeStore) {
        let modeFor = { (typeId: String) in
            sessionTypeStore.config(for: SessionTypeConfig.canonicalTypeId(typeId))?.mode
        }
        var changed = today.removeEntry(id: id, modeFor: modeFor)
        for index in allDays.indices where allDays[index].date != today.date {
            if allDays[index].removeEntry(id: id, modeFor: modeFor) { changed = true }
        }
        guard changed else { return }
        deletedSessions[id.uuidString] = Date()
        save()
    }

    /// Buries every copy of a session but one. Copies under different ids
    /// can't be told apart — same type, same start, same length, or for a
    /// note the same moment and words — yet each counted in the stats; some
    /// August 2026 days held the same sessions ten times over.
    ///
    /// Every device keeps the same copy — one with a reflection first, then
    /// the lowest id — so two devices deduplicating the same day can never
    /// bury each other's survivor between them. The copies arrived by sync,
    /// which never added them to the day's running totals, so like a merge
    /// this leaves the totals alone. Returns how many entries it removed.
    @discardableResult
    func removeDuplicateSessions() -> Int {
        let removed = buryDuplicates()
        if removed > 0 { save() }
        return removed
    }

    /// `removeDuplicateSessions` without the save, for callers that save anyway.
    private func buryDuplicates() -> Int {
        let deletedAt = Date()
        var removed = 0
        for index in allDays.indices {
            let copies = Self.duplicateIds(in: allDays[index].sessionLog)
            guard !copies.isEmpty else { continue }
            allDays[index].sessionLog.removeAll { copies.contains($0.id) }
            for id in copies { deletedSessions[id.uuidString] = deletedAt }
            Self.log.notice("Removed \(copies.count, privacy: .public) duplicate sessions on \(self.allDays[index].date, privacy: .public)")
            removed += copies.count
        }
        // `save` writes `today` back over its day, so it has to lose them too.
        if removed > 0, let updated = allDays.first(where: { $0.date == today.date }) {
            today = updated
        }
        return removed
    }

    private struct SessionIdentity: Hashable {
        var isNote: Bool
        var category: String
        /// Whole seconds: a stamp that has been through sync comes back a
        /// hair off, and the copies made different trips.
        var start: Int
        var seconds: Int
        var notes: String?
    }

    /// The ids of every copy in the log that isn't the one to keep.
    static func duplicateIds(in log: [SessionEntry]) -> Set<UUID> {
        let groups = Dictionary(grouping: log) { entry in
            SessionIdentity(isNote: entry.isNote, category: entry.category,
                            start: Int(entry.startDate.timeIntervalSinceReferenceDate.rounded()),
                            seconds: Int(entry.durationSeconds.rounded()),
                            notes: entry.isNote ? entry.reflection?.notes : nil)
        }
        var ids: Set<UUID> = []
        for copies in groups.values where copies.count > 1 {
            let kept = copies.min { a, b in
                if (a.reflection != nil) != (b.reflection != nil) { return a.reflection != nil }
                return a.id.uuidString < b.id.uuidString
            }
            ids.formUnion(copies.map(\.id).filter { $0 != kept?.id })
        }
        return ids
    }

    func lifetimeMinutes(for typeId: String) -> Int {
        allDays.reduce(0) { $0 + $1.minutes(for: typeId) }
    }

    /// Removes any historical sessions with duration <= maxSeconds across all
    /// days and reconciles totals. Persists if anything changed.
    func pruneShortSessions(maxSeconds: TimeInterval, sessionTypeStore: SessionTypeStore) {
        var changed = false
        for index in allDays.indices {
            let pruned = allDays[index].pruneShortSessions(maxSeconds: maxSeconds) { typeId in
                sessionTypeStore.config(for: typeId)?.mode
            }
            if pruned { changed = true }
        }
        if let updated = allDays.first(where: { $0.date == today.date }) {
            today = updated
        }
        if changed { save() }
    }

    func resetTodayStats() {
        today = DailyStats.empty()
        updateTodayInAllDays()
        save()
    }

    func resetLifetimeStats() {
        today = DailyStats.empty()
        allDays = [today]
        save()
    }

    /// Resets stats if the stored date doesn't match today
    func ensureToday() {
        let todayKey = DailyStats.todayKey()
        if today.date != todayKey {
            today = DailyStats.empty()
            updateTodayInAllDays()
        }
    }

    private func updateTodayInAllDays() {
        if let index = allDays.firstIndex(where: { $0.date == today.date }) {
            allDays[index] = today
        } else {
            allDays.append(today)
        }
    }

    /// Empties the store in memory as well as on disk.
    func clearAll() {
        allDays = []
        today = DailyStats(date: DayRows.key(for: Date()))
        save()
    }

    private func save() {
        updateTodayInAllDays()
        defer { onChange?() }
        guard persisted else { return }
        // Tombstones age out on the same horizon the other stores compact to.
        let cutoff = Calendar.current.date(byAdding: .day, value: -90, to: Date()) ?? .distantPast
        deletedSessions = deletedSessions.filter { $0.value > cutoff }
        if let tombstones = try? JSONEncoder().encode(deletedSessions) {
            UserDefaults.standard.set(tombstones, forKey: Self.deletedSessionsKey)
        }
        guard let data = try? JSONEncoder().encode(allDays) else { return }
        // Save to both locations for resilience
        UserDefaults.standard.set(data, forKey: Constants.Stats.allDaysKey)
        Self.saveToFile(data)
    }

    private static var statsFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Cadence", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("allDailyStats.json")
    }

    private static func saveToFile(_ data: Data) {
        try? data.write(to: statsFileURL, options: .atomic)
    }

    private static func loadAll() -> ([DailyStats], DailyStats) {
        var days: [DailyStats] = []

        // Try loading from stable file first, then fall back to UserDefaults
        if let data = try? Data(contentsOf: statsFileURL),
           let decoded = try? JSONDecoder().decode([DailyStats].self, from: data) {
            days = decoded
        } else if let data = UserDefaults.standard.data(forKey: Constants.Stats.allDaysKey),
                  let decoded = try? JSONDecoder().decode([DailyStats].self, from: data) {
            days = decoded
        }

        // Migrate legacy single-day data if present
        if let legacyData = UserDefaults.standard.data(forKey: Constants.Stats.userDefaultsKey),
           let legacy = try? JSONDecoder().decode(DailyStats.self, from: legacyData) {
            if !days.contains(where: { $0.date == legacy.date }) {
                days.append(legacy)
            }
            UserDefaults.standard.removeObject(forKey: Constants.Stats.userDefaultsKey)
        }

        let todayKey = DailyStats.todayKey()
        let todayStats = days.first(where: { $0.date == todayKey }) ?? DailyStats.empty()

        if !days.contains(where: { $0.date == todayKey }) {
            days.append(todayStats)
        }

        return (days, todayStats)
    }

    // MARK: - Mergeable sync surface

    /// Sessions are the one dataset that must *union* across devices rather
    /// than last-write-wins: two devices working the same day produce
    /// different sessions, and picking one file would discard the other's.
    /// Each entry already carries a UUID, so entries key themselves.
    struct SessionRecords: Codable {
        var version: Int = 2
        /// entry UUID → the entry, with its day so it can be re-filed.
        var sessions: MergeableMap<LoggedSession> = [:]
    }

    struct LoggedSession: Codable, Equatable {
        var dateKey: String
        var entry: SessionEntry
    }

    /// Every logged session as mergeable records, stamped at the moment the
    /// session last changed: when it ended, or later if a reflection was
    /// written for it. Without the reflection stamp, two devices holding the
    /// same session would tie on `endDate` and the merge would keep the local
    /// copy — silently discarding a reflection saved on the other device.
    func sessionRecords() -> SessionRecords {
        var records = SessionRecords()
        for day in allDays {
            for entry in day.sessionLog {
                records.sessions[entry.id.uuidString] = Mergeable(
                    LoggedSession(dateKey: day.date, entry: entry),
                    modified: max(entry.endDate, entry.reflection?.savedAt ?? entry.endDate)
                )
            }
        }
        // Deletions ride along as tombstones, stamped at the moment of the
        // delete so they outrank the other device's older live copy.
        for (id, deletedAt) in deletedSessions {
            records.sessions[id] = .tombstone(modified: deletedAt)
        }
        return records
    }

    /// This device's sessions, for upload.
    func syncPayload() -> Data? {
        try? Self.payloadEncoder.encode(sessionRecords())
    }

    /// Sorted keys, so the same sessions always encode to the same bytes. A
    /// dictionary's order differs from one build of it to the next, which
    /// made every push look like a change and re-sent the whole log —
    /// each one another chance to collide with the other device's save.
    private static let payloadEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    /// Folds another device's sessions in. New UUIDs are added; shared UUIDs
    /// keep the newer copy; tombstoned ones are removed.
    ///
    /// True when this device holds something the copy that arrived lacks —
    /// so the copy on the server is missing it, and it has to go back up.
    /// Without that, a session this device logged whose upload was lost
    /// stayed off the server until something else changed here; on
    /// 2026-10-13 the Mac's whole day never reached the phone that way.
    @discardableResult
    func merge(remoteData: Data) -> Bool {
        guard let remote = try? JSONDecoder().decode(SessionRecords.self, from: remoteData) else { return false }
        let local = sessionRecords().sessions
        let merged = Merge.maps(local: local, remote: remote.sessions)
        // Not `merged != remote`: a stamp makes the trip as seconds since
        // 1970 and comes back a hair off, so equal copies compared unequal
        // and two devices would have traded the same log forever.
        let remoteIsBehind = local.contains { id, mine in
            guard let theirs = remote.sessions[id] else { return true }
            return mine.modified.timeIntervalSince(theirs.modified) > 0.001
        }

        // Adopt every surviving tombstone, ours or theirs, so this device's
        // next push keeps carrying deletions it merely heard about.
        for (id, record) in merged where record.isDeleted {
            deletedSessions[id] = record.modified
        }

        var byDay: [String: [SessionEntry]] = [:]
        for record in merged.values {
            guard let live = record.resolved else { continue }
            byDay[live.dateKey, default: []].append(live.entry)
        }
        var days: [DailyStats] = []
        for (dateKey, entries) in byDay {
            var day = allDays.first { $0.date == dateKey } ?? DailyStats(date: dateKey)
            day.sessionLog = entries.sorted { $0.startDate < $1.startDate }
            days.append(day)
        }
        let before = allDays
        seed(days: days.sorted { $0.date < $1.date })
        // A device that never deduplicated, or a tombstone aged out, can send
        // the copies back; bury them again, and send up the tombstones.
        let buried = buryDuplicates()
        // What arrived has to reach disk, as the habit and sleep merges do.
        // Held only in memory, the other device's sessions — and the
        // reflections written on them — lasted until the app was next killed,
        // and iOS kills a backgrounded app routinely. Every launch then
        // started from this device's own file and depended on a fresh fetch
        // landing before anything was read.
        if allDays != before { save() }
        return remoteIsBehind || buried > 0
    }
}

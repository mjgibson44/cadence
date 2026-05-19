import Foundation

@Observable
final class StatsStore {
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
            merged.totalMusicSeconds += day.totalMusicSeconds
            merged.totalStandingSeconds += day.totalStandingSeconds
            merged.activeBreakSeconds += day.activeBreakSeconds
            merged.stretchBreakSeconds += day.stretchBreakSeconds
            merged.relaxBreakSeconds += day.relaxBreakSeconds
            merged.sessionLog += day.sessionLog
            return merged
        }
    }

    init() {
        let (days, todayStats) = Self.loadAll()
        allDays = days
        today = todayStats
    }

    func recordFocusSession(durationSeconds: TimeInterval, standingSeconds: TimeInterval, typeId: String, startDate: Date) {
        ensureToday()
        today.recordFocusSession(durationSeconds: durationSeconds, standingSeconds: standingSeconds, typeId: typeId, startDate: startDate)
        save()
    }

    func recordBreakSession(durationSeconds: TimeInterval, typeId: String, startDate: Date) {
        ensureToday()
        today.recordBreakSession(durationSeconds: durationSeconds, typeId: typeId, startDate: startDate)
        save()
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

    private func save() {
        updateTodayInAllDays()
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
}

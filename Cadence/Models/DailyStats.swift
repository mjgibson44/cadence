import Foundation

struct SessionEntry: Codable, Equatable, Identifiable {
    var id: UUID
    var category: String // typeId
    var durationSeconds: TimeInterval
    var startDate: Date
    var endDate: Date
    /// What the user said about this session when it ended, if they answered.
    /// Optional so every session logged before the prompt existed still
    /// decodes — a missing key is simply "not answered".
    var reflection: SessionReflection?

    var durationMinutes: Int { Int(durationSeconds / 60) }

    var categoryEnum: SessionCategory? {
        SessionCategory(rawValue: category)
    }
}

struct DailyStats: Codable, Equatable {
    var date: String // "yyyy-MM-dd"
    var focusSessionsCompleted: Int = 0
    var breakSessionsCompleted: Int = 0
    var totalFocusSeconds: TimeInterval = 0
    var totalBreakSeconds: TimeInterval = 0
    var totalMeetingSeconds: TimeInterval = 0
    var totalMusicSeconds: TimeInterval = 0
    var totalStandingSeconds: TimeInterval = 0
    var activeBreakSeconds: TimeInterval = 0
    var stretchBreakSeconds: TimeInterval = 0
    var relaxBreakSeconds: TimeInterval = 0
    var sessionLog: [SessionEntry] = []

    init(date: String,
         focusSessionsCompleted: Int = 0,
         breakSessionsCompleted: Int = 0,
         totalFocusSeconds: TimeInterval = 0,
         totalBreakSeconds: TimeInterval = 0,
         totalMeetingSeconds: TimeInterval = 0,
         totalMusicSeconds: TimeInterval = 0,
         totalStandingSeconds: TimeInterval = 0,
         activeBreakSeconds: TimeInterval = 0,
         stretchBreakSeconds: TimeInterval = 0,
         relaxBreakSeconds: TimeInterval = 0,
         sessionLog: [SessionEntry] = []) {
        self.date = date
        self.focusSessionsCompleted = focusSessionsCompleted
        self.breakSessionsCompleted = breakSessionsCompleted
        self.totalFocusSeconds = totalFocusSeconds
        self.totalBreakSeconds = totalBreakSeconds
        self.totalMeetingSeconds = totalMeetingSeconds
        self.totalMusicSeconds = totalMusicSeconds
        self.totalStandingSeconds = totalStandingSeconds
        self.activeBreakSeconds = activeBreakSeconds
        self.stretchBreakSeconds = stretchBreakSeconds
        self.relaxBreakSeconds = relaxBreakSeconds
        self.sessionLog = sessionLog
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        date = try container.decode(String.self, forKey: .date)
        focusSessionsCompleted = try container.decodeIfPresent(Int.self, forKey: .focusSessionsCompleted) ?? 0
        breakSessionsCompleted = try container.decodeIfPresent(Int.self, forKey: .breakSessionsCompleted) ?? 0
        totalFocusSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .totalFocusSeconds) ?? 0
        totalBreakSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .totalBreakSeconds) ?? 0
        totalMeetingSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .totalMeetingSeconds) ?? 0
        totalMusicSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .totalMusicSeconds) ?? 0
        totalStandingSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .totalStandingSeconds) ?? 0
        activeBreakSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .activeBreakSeconds) ?? 0
        stretchBreakSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .stretchBreakSeconds) ?? 0
        relaxBreakSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .relaxBreakSeconds) ?? 0
        sessionLog = try container.decodeIfPresent([SessionEntry].self, forKey: .sessionLog) ?? []
    }

    var totalFocusMinutes: Int { Int(totalFocusSeconds / 60) }
    var totalMeetingMinutes: Int { Int(totalMeetingSeconds / 60) }
    var totalMusicMinutes: Int { Int(totalMusicSeconds / 60) }
    var totalBreakMinutes: Int { Int(totalBreakSeconds / 60) }
    var totalStandingMinutes: Int { Int(totalStandingSeconds / 60) }
    var activeBreakMinutes: Int { Int(activeBreakSeconds / 60) }
    var stretchBreakMinutes: Int { Int(stretchBreakSeconds / 60) }
    var relaxBreakMinutes: Int { Int(relaxBreakSeconds / 60) }
    var totalSittingSeconds: TimeInterval { max(0, totalFocusSeconds - totalStandingSeconds) }
    var totalSittingMinutes: Int { Int(totalSittingSeconds / 60) }
    var totalSessions: Int { focusSessionsCompleted + breakSessionsCompleted }
    var sitStandRatio: Double? {
        guard totalStandingSeconds > 0 else { return nil }
        return totalSittingSeconds / totalStandingSeconds
    }

    /// Minutes logged for a specific typeId, computed from session log.
    /// Entries recorded under pre-redesign type ids are mapped onto the
    /// current types first (e.g. "active" → "move").
    func minutes(for typeId: String) -> Int {
        let seconds = sessionLog
            .filter { SessionTypeConfig.canonicalTypeId($0.category) == typeId }
            .reduce(0.0) { $0 + $1.durationSeconds }
        return Int(seconds / 60)
    }

    static func todayKey() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    static func empty() -> DailyStats {
        DailyStats(date: todayKey())
    }

    /// Returns the entry it logged, so the caller can hang a reflection off it.
    @discardableResult
    mutating func recordFocusSession(durationSeconds: TimeInterval, standingSeconds: TimeInterval, typeId: String, startDate: Date) -> SessionEntry {
        focusSessionsCompleted += 1
        totalFocusSeconds += durationSeconds
        totalStandingSeconds += standingSeconds
        let entry = SessionEntry(
            id: UUID(),
            category: typeId,
            durationSeconds: durationSeconds,
            startDate: startDate,
            endDate: Date()
        )
        sessionLog.append(entry)
        return entry
    }

    @discardableResult
    mutating func recordBreakSession(durationSeconds: TimeInterval, typeId: String, startDate: Date) -> SessionEntry {
        breakSessionsCompleted += 1
        totalBreakSeconds += durationSeconds
        let entry = SessionEntry(
            id: UUID(),
            category: typeId,
            durationSeconds: durationSeconds,
            startDate: startDate,
            endDate: Date()
        )
        sessionLog.append(entry)
        return entry
    }

    /// Attaches (or clears) a reflection on one of today's entries.
    @discardableResult
    mutating func setReflection(_ reflection: SessionReflection?, forEntry id: UUID) -> Bool {
        guard let index = sessionLog.firstIndex(where: { $0.id == id }) else { return false }
        sessionLog[index].reflection = reflection
        return true
    }

    /// Drops sessionLog entries with duration <= maxSeconds and reverses
    /// their contribution to the running totals. Returns true if anything
    /// was removed.
    @discardableResult
    mutating func pruneShortSessions(maxSeconds: TimeInterval, modeFor: (String) -> SessionMode?) -> Bool {
        let removed = sessionLog.filter { $0.durationSeconds <= maxSeconds }
        guard !removed.isEmpty else { return false }
        sessionLog.removeAll { $0.durationSeconds <= maxSeconds }
        for entry in removed {
            switch modeFor(entry.category) {
            case .focus:
                focusSessionsCompleted = max(0, focusSessionsCompleted - 1)
                totalFocusSeconds = max(0, totalFocusSeconds - entry.durationSeconds)
            case .break:
                breakSessionsCompleted = max(0, breakSessionsCompleted - 1)
                totalBreakSeconds = max(0, totalBreakSeconds - entry.durationSeconds)
            case .none:
                break
            }
        }
        return true
    }
}

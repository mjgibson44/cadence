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
    /// A thought recorded on its own rather than against a session: no type,
    /// no duration, just a moment and what was written at it. It shares this
    /// type so it files, renders, sorts and syncs with sessions instead of
    /// needing a parallel store — but it is not a session, and everything
    /// that counts time has to skip it.
    var isNote: Bool

    var durationMinutes: Int { Int(durationSeconds / 60) }

    init(id: UUID, category: String, durationSeconds: TimeInterval,
         startDate: Date, endDate: Date, reflection: SessionReflection? = nil,
         isNote: Bool = false) {
        self.id = id
        self.category = category
        self.durationSeconds = durationSeconds
        self.startDate = startDate
        self.endDate = endDate
        self.reflection = reflection
        self.isNote = isNote
    }

    /// Hand-written because Swift's synthesized decoder ignores default values
    /// and demands every non-optional key. Adding `isNote` with a synthesized
    /// decoder would have failed on every entry ever saved.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        category = try container.decode(String.self, forKey: .category)
        durationSeconds = try container.decode(TimeInterval.self, forKey: .durationSeconds)
        startDate = try container.decode(Date.self, forKey: .startDate)
        endDate = try container.decode(Date.self, forKey: .endDate)
        reflection = try container.decodeIfPresent(SessionReflection.self, forKey: .reflection)
        isNote = try container.decodeIfPresent(Bool.self, forKey: .isNote) ?? false
    }

    /// A standalone entry. Start and end are the same instant, so it takes no
    /// room on the grid and reads as a timestamp rather than a span.
    static func note(reflection: SessionReflection, at date: Date = Date()) -> SessionEntry {
        SessionEntry(id: UUID(), category: "", durationSeconds: 0,
                     startDate: date, endDate: date,
                     reflection: reflection, isNote: true)
    }
}

struct DailyStats: Codable, Equatable {
    var date: String // "yyyy-MM-dd"
    var focusSessionsCompleted: Int = 0
    var breakSessionsCompleted: Int = 0
    var totalFocusSeconds: TimeInterval = 0
    var totalBreakSeconds: TimeInterval = 0
    var totalMeetingSeconds: TimeInterval = 0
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
        totalStandingSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .totalStandingSeconds) ?? 0
        activeBreakSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .activeBreakSeconds) ?? 0
        stretchBreakSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .stretchBreakSeconds) ?? 0
        relaxBreakSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .relaxBreakSeconds) ?? 0
        sessionLog = try container.decodeIfPresent([SessionEntry].self, forKey: .sessionLog) ?? []
    }

    var totalFocusMinutes: Int { Int(totalFocusSeconds / 60) }
    var totalMeetingMinutes: Int { Int(totalMeetingSeconds / 60) }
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
            .filter { !$0.isNote && SessionTypeConfig.canonicalTypeId($0.category) == typeId }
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
            // From its own length, not the clock: a session ended at your last
            // keystroke, banked after the Mac slept, or cut short by a
            // backdated switch ended then — not whenever it was written down.
            endDate: startDate.addingTimeInterval(durationSeconds)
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
            // From its own length, not the clock: a session ended at your last
            // keystroke, banked after the Mac slept, or cut short by a
            // backdated switch ended then — not whenever it was written down.
            endDate: startDate.addingTimeInterval(durationSeconds)
        )
        sessionLog.append(entry)
        return entry
    }

    /// Files a thought with no session behind it. Nothing about the day's
    /// counted time changes — it isn't a session, so no counter moves.
    @discardableResult
    mutating func recordNote(_ reflection: SessionReflection, at date: Date = Date()) -> SessionEntry {
        let entry = SessionEntry.note(reflection: reflection, at: date)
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

    /// Drops one entry by id and reverses its contribution to the running
    /// totals (a note never contributed). Returns true when this day held it.
    @discardableResult
    mutating func removeEntry(id: UUID, modeFor: (String) -> SessionMode?) -> Bool {
        guard let index = sessionLog.firstIndex(where: { $0.id == id }) else { return false }
        let entry = sessionLog.remove(at: index)
        guard !entry.isNote else { return true }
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
        return true
    }

    /// Drops sessionLog entries with duration <= maxSeconds and reverses
    /// their contribution to the running totals. Returns true if anything
    /// was removed.
    @discardableResult
    mutating func pruneShortSessions(maxSeconds: TimeInterval, modeFor: (String) -> SessionMode?) -> Bool {
        // Notes have no duration by definition, so a length-based prune would
        // delete every one of them on the next launch.
        let isTooShort = { (entry: SessionEntry) in
            !entry.isNote && entry.durationSeconds <= maxSeconds
        }
        let removed = sessionLog.filter(isTooShort)
        guard !removed.isEmpty else { return false }
        sessionLog.removeAll(where: isTooShort)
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

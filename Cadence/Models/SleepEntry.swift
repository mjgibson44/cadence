import Foundation

/// One night of sleep, keyed by the wake date. Times are minutes relative to
/// midnight of that date: bedtime is negative when it falls the evening
/// before (9:30pm → -150), wake is positive (7:00am → 420).
struct SleepEntry: Codable, Equatable {
    var dateKey: String // yyyy-MM-dd of the morning you woke up
    var bedMinutes: Int?
    var wakeMinutes: Int?
    /// How the night went, beyond its hours — free text, the way every entry
    /// in the app now says what it has to say.
    var notes: String

    init(dateKey: String, bedMinutes: Int?, wakeMinutes: Int?, notes: String = "") {
        self.dateKey = dateKey
        self.bedMinutes = bedMinutes
        self.wakeMinutes = wakeMinutes
        self.notes = notes
    }

    private enum CodingKeys: String, CodingKey {
        case dateKey, bedMinutes, wakeMinutes, notes
    }

    /// The symptom chips the sheet used to offer, still on every night saved
    /// before they were dropped.
    private enum LegacyKeys: String, CodingKey {
        case symptoms
    }

    /// Hand-written so a night saved under any earlier shape still decodes —
    /// a missing key is simply "nothing noted", and the symptoms that used to
    /// be picked from a list are folded into the text rather than discarded.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        dateKey = try container.decode(String.self, forKey: .dateKey)
        bedMinutes = try container.decodeIfPresent(Int.self, forKey: .bedMinutes)
        wakeMinutes = try container.decodeIfPresent(Int.self, forKey: .wakeMinutes)
        let written = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        let legacy = try decoder.container(keyedBy: LegacyKeys.self)
        let symptoms = try legacy.decodeIfPresent([String].self, forKey: .symptoms) ?? []
        notes = SessionReflection.joined(symptoms + [written])
    }

    /// Only the text is written back, so a night migrates the first time it
    /// is saved and the old key never comes round again.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(dateKey, forKey: .dateKey)
        try container.encodeIfPresent(bedMinutes, forKey: .bedMinutes)
        try container.encodeIfPresent(wakeMinutes, forKey: .wakeMinutes)
        try container.encode(notes, forKey: .notes)
    }

    /// Nothing recorded at all — the store treats saving one of these as a
    /// delete.
    var isEmpty: Bool {
        bedMinutes == nil && wakeMinutes == nil
            && notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The entry grid's night window: 8:00pm the evening before → 3:00am.
    static let nightWindow = (-240, 180)
    /// The morning window: 3:00am → noon.
    static let morningWindow = (180, 720)
    static let slotMinutes = 15
    static var slotsPerHour: Int { 60 / slotMinutes }

    /// How many cells a window draws — the windows are different lengths.
    static func slots(in window: (Int, Int)) -> Int {
        (window.1 - window.0) / slotMinutes
    }

    /// 0-based 30-minute slot inside the night window, nil when out of range.
    var bedSlot: Int? { Self.slot(for: bedMinutes, window: Self.nightWindow) }
    var wakeSlot: Int? { Self.slot(for: wakeMinutes, window: Self.morningWindow) }

    /// The full night's duration: bedtime (possibly the evening before, stored
    /// negative) through wake. Nil until both ends are entered.
    var nightDurationMinutes: Int? {
        guard let bedMinutes, let wakeMinutes, wakeMinutes > bedMinutes else { return nil }
        return wakeMinutes - bedMinutes
    }

    static func slot(for minutes: Int?, window: (Int, Int)) -> Int? {
        guard let minutes, minutes >= window.0, minutes < window.1 else { return nil }
        return (minutes - window.0) / slotMinutes
    }

    static func minutes(forSlot slot: Int, window: (Int, Int)) -> Int {
        window.0 + slot * slotMinutes
    }

    /// A clock time — minutes from its own midnight — as the quarter hour it
    /// falls in inside `window`. In a window reaching back before midnight an
    /// evening time like 9:30pm is the previous evening; anything outside the
    /// window is pulled to its nearest edge.
    static func minutes(clock: Int, in window: (Int, Int)) -> Int {
        let adjusted = clock >= 12 * 60 && window.0 < 0 ? clock - 24 * 60 : clock
        let clamped = min(max(adjusted, window.0), window.1 - slotMinutes)
        let remainder = ((clamped % slotMinutes) + slotMinutes) % slotMinutes
        return clamped - remainder
    }
}

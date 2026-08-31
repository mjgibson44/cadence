import Foundation

/// The overall read on a session. One of three, so a finished session can
/// carry a single mood chip in the summary lists.
enum SessionMood: String, Codable, CaseIterable, Identifiable {
    case great, meh, low

    var id: String { rawValue }

    var label: String {
        switch self {
        case .great: "Great"
        case .meh: "Meh"
        case .low: "Low"
        }
    }

    /// How the drawn face's mouth curves: up, flat, down. SF Symbols has a
    /// smiling face but no neutral or frowning one, so the set is drawn.
    var mouthCurve: CGFloat {
        switch self {
        case .great: 1
        case .meh: 0
        case .low: -1
        }
    }
}

/// What the user said about a session once it ended: an overall mood, any
/// number of feelings, and free text.
///
/// Every answer is optional. Skipping the initial prompt stores nothing, and
/// a reflection that's only a note — or only a mood — is perfectly valid. An
/// empty reflection may also be retained as a dated sync marker after an edit
/// clears older answers.
struct SessionReflection: Codable, Equatable {
    var mood: SessionMood?
    var feelings: [String]
    var health: [String]
    var notes: String
    /// Set when this entry is a meal: what was in it and how it sat. Nil on
    /// everything else, which is how a meal is told apart from a session or a
    /// plain written entry.
    var food: FoodLog?
    /// When this was written, which is *later* than the session it describes.
    /// Sync stamps the session record with it so a reflection added on one
    /// device beats the other device's copy of the same, un-reflected session.
    var savedAt: Date

    init(mood: SessionMood? = nil, feelings: [String] = [], health: [String] = [],
         notes: String = "", food: FoodLog? = nil, savedAt: Date = Date()) {
        self.mood = mood
        self.feelings = feelings
        self.health = health
        self.notes = notes
        self.food = food
        self.savedAt = savedAt
    }

    /// Written by hand rather than synthesized: a missing key here should mean
    /// "not answered", not a decode failure that drops the whole session log.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mood = try container.decodeIfPresent(SessionMood.self, forKey: .mood)
        feelings = try container.decodeIfPresent([String].self, forKey: .feelings) ?? []
        health = try container.decodeIfPresent([String].self, forKey: .health) ?? []
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        food = try container.decodeIfPresent(FoodLog.self, forKey: .food)
        savedAt = try container.decodeIfPresent(Date.self, forKey: .savedAt) ?? Date()
    }

    var trimmedNotes: String {
        notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Nothing is currently shown for this reflection. A meal with nothing
    /// picked and nothing written counts as empty too — it would file as a
    /// timestamp with no meal in it.
    var isEmpty: Bool {
        mood == nil && feelings.isEmpty && health.isEmpty && trimmedNotes.isEmpty
            && (food?.isEmpty ?? true)
    }

    /// The feeling words the prompt offers, in the order they're shown —
    /// the draining ones first, then the energizing ones.
    static let feelingOptions = [
        "Tired", "Frustrated", "Stuck", "Angry",
        "Motivated", "Energized", "Frantic", "Buzzing",
    ]

    static let healthOptions = [
        "Headache", "Nauseous", "Tired", "Hungry", "Lethargic",
    ]
}

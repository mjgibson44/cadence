import Foundation

/// What the user wrote about a session, a meal or a moment: one piece of free
/// text, and nothing else.
///
/// It used to be a questionnaire — an overall mood, feeling chips, health
/// chips, and a meal's ingredients and how it sat. Those are gone; everything
/// is said in the one box now. Nothing written under the old form is lost:
/// `init(from:)` folds every answer it finds into the text, so a reflection
/// saved as chips reads back as a sentence.
///
/// The text is optional. Skipping the prompt stores nothing, and an empty
/// reflection may still be retained as a dated sync marker after an edit
/// cleared what was there.
struct SessionReflection: Codable, Equatable {
    var notes: String
    /// When this was written, which is *later* than the session it describes.
    /// Sync stamps the session record with it so a reflection added on one
    /// device beats the other device's copy of the same, un-reflected session.
    var savedAt: Date

    init(notes: String = "", savedAt: Date = Date()) {
        self.notes = notes
        self.savedAt = savedAt
    }

    private enum CodingKeys: String, CodingKey {
        case notes, savedAt
    }

    /// The questionnaire's keys, still on every record written before this
    /// change — and still arriving from a device that hasn't updated.
    private enum LegacyKeys: String, CodingKey {
        case mood, feelings, health, food
    }

    private enum LegacyFoodKeys: String, CodingKey {
        case meal, ingredients, before, after
    }

    /// Written by hand rather than synthesized: a missing key here should mean
    /// "not answered", not a decode failure that drops the whole session log.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        savedAt = try container.decodeIfPresent(Date.self, forKey: .savedAt) ?? Date()

        let written = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        let legacy = try decoder.container(keyedBy: LegacyKeys.self)
        // In the order the old form asked them, so a merged reflection reads
        // the way the entry used to be laid out: the meal, then the mood and
        // feelings, then what was written underneath.
        var answers: [String] = []
        if let food = try? legacy.nestedContainer(keyedBy: LegacyFoodKeys.self, forKey: .food) {
            if let meal = try food.decodeIfPresent(String.self, forKey: .meal) {
                answers.append(meal)
            }
            for key in [LegacyFoodKeys.ingredients, .before, .after] {
                answers += (try? food.decodeIfPresent([String].self, forKey: key)) ?? []
            }
        }
        if let mood = try legacy.decodeIfPresent(String.self, forKey: .mood) {
            answers.append(mood.capitalized)
        }
        for key in [LegacyKeys.feelings, .health] {
            answers += try legacy.decodeIfPresent([String].self, forKey: key) ?? []
        }
        notes = Self.joined(answers + [written])
    }

    /// Only the text is written back, so a record migrates the first time it
    /// is saved and the old keys never come round again.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(notes, forKey: .notes)
        try container.encode(savedAt, forKey: .savedAt)
    }

    var trimmedNotes: String {
        notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Nothing is currently shown for this reflection.
    var isEmpty: Bool { trimmedNotes.isEmpty }

    /// Several separate things said, run together as one piece of text: each
    /// closed with a full stop unless it already ends in punctuation of its
    /// own, blanks dropped.
    static func joined(_ pieces: [String]) -> String {
        var text = ""
        for piece in pieces.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        where !piece.isEmpty {
            guard let last = text.last else {
                text = piece
                continue
            }
            text += (".!?".contains(last) ? " " : ". ") + piece
        }
        return text
    }
}

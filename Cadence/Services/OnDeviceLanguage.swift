#if os(macOS)
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// The optional language features, all on Apple's on-device model: nothing
/// leaves the device, nothing costs anything, and on a system without the
/// model none of it appears. Every one has a plain version that works
/// without it — the list, the plan, the numbers — so the model only ever adds
/// words, never facts. The facts are worked out in code first and handed to
/// it; it isn't trusted to find them.
enum OnDeviceLanguage {
    enum Failure: LocalizedError {
        case unavailable
        var errorDescription: String? { "Apple’s on-device model isn’t available here." }
    }

    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, iOS 26.0, *) {
            return SystemLanguageModel.default.isAvailable
        }
        #endif
        return false
    }

    /// Reads an ideal day out of a sentence.
    static func draft(from text: String) async throws -> DayDraft {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, iOS 26.0, *), SystemLanguageModel.default.isAvailable {
            let session = LanguageModelSession(instructions: """
                You turn someone's description of their ideal working day into structured fields. \
                Use only what they said. Times are 24-hour, like 08:00 or 16:30. \
                General work time is not an item — only things with a time or place of their own.
                """)
            let generated = try await session.respond(to: text, generating: GeneratedDay.self).content
            return DayDraft(
                start: generated.start, end: generated.end,
                items: generated.items.map {
                    DayDraft.Item(name: $0.name, kind: $0.kind.draftKind, time: $0.time,
                                  followsPrevious: $0.followsPrevious, endsDay: $0.endsDay,
                                  minutes: $0.minutes)
                },
                standingDesk: generated.standingDesk, unused: generated.unused)
        }
        #endif
        throw Failure.unavailable
    }

    /// Two sentences for the morning sheet, from facts worked out in code.
    static func morningNote(facts: String) async throws -> String {
        try await write(instructions: """
            You write a two-sentence morning note for someone's day planner, from the facts given. \
            Be concrete and warm, mention the day's shape, and never add anything the facts don't say. \
            No greeting, no lists.
            """, prompt: facts)
    }

    /// A few lines on the week, from a digest worked out in code.
    static func weekReview(digest: String) async throws -> String {
        try await write(instructions: """
            You look back on someone's week for them, using only the facts and notes given. \
            Write three short lines: what went well, what got in the way, and one thing to try next week. \
            Plain words, no preamble, no invented details.
            """, prompt: digest)
    }

    private static func write(instructions: String, prompt: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, iOS 26.0, *), SystemLanguageModel.default.isAvailable {
            let session = LanguageModelSession(instructions: instructions)
            return try await session.respond(to: prompt).content
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        #endif
        throw Failure.unavailable
    }
}

#if canImport(FoundationModels)
@available(macOS 26.0, iOS 26.0, *)
@Generable
struct GeneratedDay {
    @Guide(description: "When the working day starts, as a 24-hour time like 08:00. Empty if not said.")
    var start: String
    @Guide(description: "When the working day ends, as a 24-hour time like 16:30. Empty if not said.")
    var end: String
    @Guide(description: "Things with a time of their own, such as a workout, lunch or wrapping up, in the order they happen.")
    var items: [GeneratedItem]
    @Guide(description: "Whether they have a standing desk. True unless they say otherwise.")
    var standingDesk: Bool
    @Guide(description: "Anything they said that none of the other fields can hold, in their words. Empty if nothing.")
    var unused: [String]
}

@available(macOS 26.0, iOS 26.0, *)
@Generable
enum GeneratedKind {
    case workout, meal, focus, rest, other

    var draftKind: DayDraft.Kind {
        switch self {
        case .workout: .workout
        case .meal: .meal
        case .focus: .focus
        case .rest: .rest
        case .other: .other
        }
    }
}

@available(macOS 26.0, iOS 26.0, *)
@Generable
struct GeneratedItem {
    @Guide(description: "A short name, like Workout, Lunch or Wrap up")
    var name: String
    var kind: GeneratedKind
    @Guide(description: "Its ideal start as a 24-hour time like 11:00, or empty if it follows the previous item or ends the day")
    var time: String
    @Guide(description: "True if it comes straight after the previous item")
    var followsPrevious: Bool
    @Guide(description: "True if it is how the day finishes")
    var endsDay: Bool
    @Guide(description: "How long it lasts, in minutes", .range(5...240))
    var minutes: Int
}
#endif
#endif

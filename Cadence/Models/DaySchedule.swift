import Foundation

struct ScheduleEntry: Identifiable, Codable, Equatable {
    let id: UUID
    var typeId: String
    var startTime: Date
    var endTime: Date
    var source: EntrySource
    /// Calendar event title (only for .calendarEvent entries)
    var eventTitle: String?

    var durationSeconds: TimeInterval { endTime.timeIntervalSince(startTime) }
    var durationMinutes: Int { Int(durationSeconds / 60) }

    enum EntrySource: String, Codable {
        case generated
        case calendarEvent
    }
}

struct DaySchedule: Codable, Equatable {
    var entries: [ScheduleEntry]
    var generatedAt: Date
    var dayDate: String
    var currentIndex: Int = 0

    var nextEntry: ScheduleEntry? {
        guard currentIndex < entries.count else { return nil }
        return entries[currentIndex]
    }

    var remainingEntries: [ScheduleEntry] {
        Array(entries.dropFirst(currentIndex))
    }

    var isComplete: Bool {
        currentIndex >= entries.count
    }

    mutating func advanceToNext() {
        currentIndex += 1
    }

    /// Total planned minutes for a given type
    func plannedMinutes(for typeId: String) -> Int {
        entries
            .filter { $0.typeId == typeId && $0.source == .generated }
            .reduce(0) { $0 + $1.durationMinutes }
    }
}

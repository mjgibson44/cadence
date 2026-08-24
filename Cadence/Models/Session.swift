import Foundation

struct Session: Codable, Equatable {
    let mode: SessionMode
    let typeId: String
    let totalDuration: TimeInterval
    let startDate: Date
    let targetEndDate: Date

    var remaining: TimeInterval {
        max(0, targetEndDate.timeIntervalSince(Date()))
    }

    var elapsed: TimeInterval {
        Date().timeIntervalSince(startDate)
    }

    /// Time accrued past the planned duration. Grows while a completed
    /// session sits on the completion screen before the user moves on.
    var overtime: TimeInterval {
        max(0, elapsed - totalDuration)
    }

    var isComplete: Bool {
        remaining <= 0
    }

    var progress: Double {
        guard totalDuration > 0 else { return 1.0 }
        return min(1.0, elapsed / totalDuration)
    }

    init(typeId: String, mode: SessionMode, durationSeconds: TimeInterval) {
        self.typeId = typeId
        self.mode = mode
        self.totalDuration = durationSeconds
        self.startDate = Date()
        self.targetEndDate = Date().addingTimeInterval(durationSeconds)
    }

    init(extending previous: Session, additionalSeconds: TimeInterval) {
        self.typeId = previous.typeId
        self.mode = previous.mode
        self.totalDuration = previous.totalDuration + additionalSeconds
        self.startDate = previous.startDate
        self.targetEndDate = previous.targetEndDate.addingTimeInterval(additionalSeconds)
    }

    /// Rebuilds a session from a persisted snapshot, preserving its original
    /// start and target so elapsed/remaining stay truthful across launches.
    init(typeId: String, mode: SessionMode, totalDuration: TimeInterval, startDate: Date, targetEndDate: Date) {
        self.typeId = typeId
        self.mode = mode
        self.totalDuration = totalDuration
        self.startDate = startDate
        self.targetEndDate = targetEndDate
    }

    /// Re-target the end date of an existing session to an arbitrary instant
    /// while preserving the original start.
    init(retiming previous: Session, newEnd: Date) {
        self.typeId = previous.typeId
        self.mode = previous.mode
        self.startDate = previous.startDate
        self.targetEndDate = newEnd
        self.totalDuration = max(0, newEnd.timeIntervalSince(previous.startDate))
    }
}

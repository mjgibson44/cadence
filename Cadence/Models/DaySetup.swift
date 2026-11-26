import Foundation

/// Today's lunch and workout, as the Day Planner sets them up: lunch at a
/// time, and a workout — or none — just before or after it, or at a time of
/// its own. Starts from the ideal day and changes only today.
struct DaySetup: Codable, Equatable {
    enum Workout: String, Codable, CaseIterable, Identifiable {
        case none, beforeLunch, afterLunch

        var id: String { rawValue }

        var label: String {
            switch self {
            case .none: "No workout"
            case .beforeLunch: "Before lunch"
            case .afterLunch: "After lunch"
            }
        }

        /// Its word in the morning sheet's Workout control.
        var segmentLabel: String {
            self == .none ? "None" : label
        }
    }

    var workout: Workout
    /// When lunch starts, in minutes from midnight.
    var lunchMinute: Int
    /// When the workout starts, in minutes from midnight. Kept while there's
    /// no workout, so turning it back on puts it where it was.
    var workoutMinute: Int
    var lunchMinutes: Int
    var workoutMinutes: Int

    static let lunchId = "lunch"
    static let workoutId = "workout"

    /// Before or after lunch: the workout moved to sit right against it.
    mutating func setWorkout(_ choice: Workout) {
        workout = choice
        switch choice {
        case .beforeLunch: workoutMinute = lunchMinute - workoutMinutes
        case .afterLunch: workoutMinute = lunchMinute + lunchMinutes
        case .none: break
        }
    }

    /// Lunch moved, and a workout before or after it moved along with it.
    mutating func setLunchMinute(_ minute: Int) {
        let delta = minute - lunchMinute
        lunchMinute = minute
        workoutMinute += delta
    }

    /// The workout moved on its own: before or after lunch follows from
    /// where it now starts.
    mutating func setWorkoutMinute(_ minute: Int) {
        workoutMinute = minute
        if workout != .none {
            workout = minute < lunchMinute ? .beforeLunch : .afterLunch
        }
    }

    // MARK: - From and onto the ideal day

    /// What the ideal day already says: its lunch and workout where they'd
    /// land, and none when it has no workout.
    static func usual(from template: DayTemplate) -> DaySetup {
        let lunch = lunchAnchor(in: template.anchors)
        let workout = workoutAnchor(in: template.anchors)
        let lunchMinutes = lunch?.minutes ?? 45
        let workoutMinutes = workout?.minutes ?? 60
        let lunchMinute = lunch.flatMap { startMinute(of: $0, in: template.anchors) } ?? 12 * 60 + 30
        let workoutStart = workout.flatMap { startMinute(of: $0, in: template.anchors) }
        let choice: Workout = workoutStart.map { $0 < lunchMinute ? .beforeLunch : .afterLunch } ?? .none
        return DaySetup(workout: choice, lunchMinute: lunchMinute,
                        workoutMinute: workoutStart ?? lunchMinute - workoutMinutes,
                        lunchMinutes: lunchMinutes, workoutMinutes: workoutMinutes)
    }

    /// The ideal day with today's lunch and workout in place of its own,
    /// each at its time, the earlier first; its other anchors after them.
    func applied(to template: DayTemplate, mealTypeId: String?, workoutTypeId: String?) -> DayTemplate {
        var result = template
        let lunchOld = Self.lunchAnchor(in: template.anchors)
        let workoutOld = Self.workoutAnchor(in: template.anchors)
        let others = template.anchors.filter { $0.id != lunchOld?.id && $0.id != workoutOld?.id }

        var lunch = lunchOld ?? DayAnchor(id: Self.lunchId, name: "Lunch", typeId: mealTypeId ?? "eat",
                                          timing: .at(minute: lunchMinute), minutes: lunchMinutes,
                                          flexibility: .half)
        lunch.timing = .at(minute: lunchMinute)
        var placed = [lunch]
        if workout != .none {
            var anchor = workoutOld ?? DayAnchor(id: Self.workoutId, name: "Workout",
                                                 typeId: workoutTypeId ?? "move",
                                                 timing: .at(minute: workoutMinute),
                                                 minutes: workoutMinutes, flexibility: .half)
            anchor.timing = .at(minute: workoutMinute)
            placed.insert(anchor, at: workoutMinute < lunchMinute ? 0 : 1)
        }
        result.anchors = placed + others
        return result
    }

    static func lunchAnchor(in anchors: [DayAnchor]) -> DayAnchor? {
        anchors.first { $0.id == lunchId }
            ?? anchors.first { AppState.isMealName($0.name) }
    }

    static func workoutAnchor(in anchors: [DayAnchor]) -> DayAnchor? {
        anchors.first { $0.id == workoutId }
            ?? anchors.first { $0.name.localizedCaseInsensitiveContains("workout") }
    }

    /// Where an anchor starts on the ideal day: its own time, or straight
    /// after the one it follows.
    static func startMinute(of anchor: DayAnchor, in anchors: [DayAnchor], depth: Int = 0) -> Int? {
        guard depth < anchors.count else { return nil }
        switch anchor.timing {
        case .at(let minute): return minute
        case .after(let id):
            guard let previous = anchors.first(where: { $0.id == id }),
                  let start = startMinute(of: previous, in: anchors, depth: depth + 1) else { return nil }
            return start + previous.minutes
        case .atEnd: return nil
        }
    }
}

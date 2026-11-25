import Foundation

/// The last seven days in facts, worked out in code and shown as they are.
struct WeekDigest: Equatable {
    var facts: [String]

    static func make(days: [DailyStats], contexts: [String: DayContext],
                     focusTypeId: String, workoutTypeId: String?,
                     today: Date, calendar: Calendar = .current) -> WeekDigest {
        let keys = (0..<7).compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: today)).map(DayRows.key(for:))
        }
        let week = Set(keys)
        var facts: [String] = []

        let started = keys.compactMap { contexts[$0] }.filter { $0.startedAt != nil }
        if !started.isEmpty {
            let home = started.filter { !$0.isUnusual && $0.resolvedDayType == .home }.count
            let office = started.filter { !$0.isUnusual && $0.resolvedDayType == .office }.count
            let different = started.filter(\.isUnusual).count
            var kinds: [String] = []
            if home > 0 { kinds.append("\(home) home") }
            if office > 0 { kinds.append("\(office) office") }
            if different > 0 { kinds.append("\(different) different") }
            facts.append("Started \(started.count) of the last 7 days: " + kinds.joined(separator: ", ") + ".")
        }

        let weekDays = days.filter { week.contains($0.date) }
        let focus = weekDays.map { ($0.date, $0.minutes(for: focusTypeId)) }
        let totalFocus = focus.reduce(0) { $0 + $1.1 }
        if totalFocus > 0, let best = focus.max(by: { $0.1 < $1.1 }), let bestDate = DayRows.date(for: best.0) {
            facts.append("Focus: \(TimeFormatting.durationLabel(minutes: totalFocus)) in all, most on "
                         + "\(bestDate.formatted(.dateTime.weekday(.wide))) "
                         + "(\(TimeFormatting.durationLabel(minutes: best.1))).")
        }
        if let workoutTypeId {
            let workoutDays = weekDays.filter { day in
                day.sessionLog.contains { $0.category == workoutTypeId && $0.durationSeconds >= 20 * 60 }
            }.count
            facts.append("Worked out on \(workoutDays) day\(workoutDays == 1 ? "" : "s").")
        }

        return WeekDigest(facts: facts)
    }
}

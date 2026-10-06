#if os(macOS)
import Foundation

/// The last seven days in facts: worked out in code, shown as they are, and —
/// where the on-device model is available — handed to it to write up. The
/// model is never asked to count anything; it's told.
struct WeekDigest: Equatable {
    var facts: [String]
    /// What you wrote this week, trimmed to fit the model's small window.
    var notes: [String]

    /// Facts first, then notes, as one prompt.
    var prompt: String {
        var text = "Facts about the week:\n" + facts.map { "- \($0)" }.joined(separator: "\n")
        if !notes.isEmpty {
            text += "\n\nWhat they wrote during the week:\n" + notes.map { "- \($0)" }.joined(separator: "\n")
        }
        return text
    }

    static func make(days: [DailyStats], contexts: [String: DayContext], events: [PilotEvent],
                     focusTypeId: String, breakTypeId: String?, workoutTypeId: String?,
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

        let weekEvents = events.filter { week.contains(DayRows.key(for: $0.at)) }
        var breaks = 0, missed = 0, prompts = 0, stood = 0, undone = 0
        for event in weekEvents {
            switch event.kind {
            case .sessionStarted(let typeId, _, _, _, _) where typeId == breakTypeId: breaks += 1
            case .breakInterrupted: missed += 1
            case .pilotSkipped(let typeId, _) where typeId == breakTypeId: missed += 1
            case .posturePrompted(to: .stand): prompts += 1
            case .postureSwitched(to: .stand, prompted: true): stood += 1
            case .planChangeUndone: undone += 1
            default: continue
            }
        }
        if breaks + missed > 0 {
            facts.append("Breaks: \(breaks) taken, \(missed) skipped or typed through.")
        }
        if prompts > 0 {
            facts.append("Stood up for \(stood) of \(prompts) stand-up prompts.")
        }
        if undone > 0 {
            facts.append("Put \(undone) plan change\(undone == 1 ? "" : "s") back the way it was.")
        }

        let notes = weekDays
            .flatMap(\.sessionLog)
            .sorted { $0.startDate < $1.startDate }
            .compactMap { $0.reflection?.trimmedNotes }
            .filter { !$0.isEmpty }
            .suffix(12)
            .map { $0.count > 160 ? String($0.prefix(157)) + "…" : $0 }
        return WeekDigest(facts: facts, notes: Array(notes))
    }
}
#endif

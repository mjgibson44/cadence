import EventKit
import Foundation

enum ScheduleGenerator {

    struct GoalInput {
        let typeId: String
        let remainingMinutes: Int
        let mode: SessionMode
    }

    static func generate(
        calendarEvents: [EKEvent],
        sessionTypes: [SessionTypeConfig],
        stats: DailyStats,
        startTime: Date,
        endOfDayHour: Int,
        endOfDayMinute: Int
    ) -> DaySchedule {
        let calendar = Calendar.current
        let endTime = calendar.date(bySettingHour: endOfDayHour, minute: endOfDayMinute, second: 0, of: startTime)
            ?? startTime.addingTimeInterval(8 * 3600)

        // Round start time up to next 5-minute boundary
        let roundedStart = roundUp(startTime)

        guard roundedStart < endTime else {
            return DaySchedule(entries: [], generatedAt: Date(), dayDate: DailyStats.todayKey())
        }

        // Build calendar event entries
        let eventEntries = calendarEvents
            .filter { $0.endDate > roundedStart && $0.startDate < endTime }
            .map { event in
                ScheduleEntry(
                    id: UUID(),
                    typeId: "calendar",
                    startTime: max(event.startDate, roundedStart),
                    endTime: min(event.endDate, endTime),
                    source: .calendarEvent,
                    eventTitle: event.title,
                    calendarEventIdentifier: event.eventIdentifier
                )
            }

        // Calculate remaining goals
        var goals: [GoalInput] = []
        for config in sessionTypes {
            let logged = stats.minutes(for: config.id)
            let remaining = config.dailyGoalMinutes - logged
            if remaining > 0 {
                goals.append(GoalInput(typeId: config.id, remainingMinutes: remaining, mode: config.mode))
            }
        }

        // Find free slots between calendar events
        let freeSlots = findFreeSlots(from: roundedStart, to: endTime, events: eventEntries)

        // Separate goals by type
        let lunchGoal = goals.first { $0.typeId == "lunch" }
        let focusGoals = goals.filter { $0.mode == .focus }
        let breakGoals = goals.filter { $0.mode == .break && $0.typeId != "lunch" }

        // Calculate total minutes needed
        let focusMinutesNeeded = focusGoals.reduce(0) { $0 + $1.remainingMinutes }
        let breakMinutesNeeded = breakGoals.reduce(0) { $0 + $1.remainingMinutes }
        let lunchMinutes = lunchGoal?.remainingMinutes ?? 0

        var generatedEntries: [ScheduleEntry] = []

        // Step 1: Place lunch in the slot closest to noon
        var slotsAfterLunch = freeSlots
        if lunchMinutes > 0 {
            let noonTarget = calendar.date(bySettingHour: Constants.AutoMode.lunchTargetHour, minute: 0, second: 0, of: startTime) ?? startTime
            if let (slotIndex, lunchStart) = findBestSlotForLunch(slots: slotsAfterLunch, target: noonTarget, durationMinutes: lunchMinutes) {
                let lunchEnd = lunchStart.addingTimeInterval(Double(lunchMinutes) * 60)
                generatedEntries.append(ScheduleEntry(
                    id: UUID(),
                    typeId: "lunch",
                    startTime: lunchStart,
                    endTime: lunchEnd,
                    source: .generated
                ))
                // Split the slot around lunch
                slotsAfterLunch = splitSlot(slots: slotsAfterLunch, at: slotIndex, removing: lunchStart...lunchEnd)
            }
        }

        // Step 2: Fill remaining slots alternating focus and break
        // Pattern: focus, break, focus, break... (never two breaks in a row)
        let focusBlockDuration = Constants.AutoMode.focusBlockMinutes
        var remainingFocusMinutes = focusMinutesNeeded
        var breakQueue = buildBreakQueue(from: breakGoals)
        var breakQueueIndex = 0
        var lastWasFocus = false

        for slot in slotsAfterLunch {
            var cursor = slot.start
            let slotEnd = slot.end

            while cursor < slotEnd {
                let availableMinutes = Int(slotEnd.timeIntervalSince(cursor) / 60)
                guard availableMinutes >= 5 else { break }

                // After a focus block, insert one break (cycling through types)
                if lastWasFocus && breakQueueIndex < breakQueue.count {
                    let (breakTypeId, breakMinutes) = breakQueue[breakQueueIndex]
                    let actualMinutes = min(breakMinutes, availableMinutes)
                    if actualMinutes >= 5 {
                        let breakEnd = cursor.addingTimeInterval(Double(actualMinutes) * 60)
                        generatedEntries.append(ScheduleEntry(
                            id: UUID(),
                            typeId: breakTypeId,
                            startTime: cursor,
                            endTime: breakEnd,
                            source: .generated
                        ))
                        cursor = breakEnd
                        breakQueueIndex += 1
                        lastWasFocus = false
                        continue
                    }
                }

                // Insert a focus block
                if remainingFocusMinutes > 0 {
                    let blockMinutes = min(focusBlockDuration, availableMinutes, remainingFocusMinutes)
                    if blockMinutes >= 5 {
                        let focusTypeId = focusGoals.first?.typeId ?? "focus"
                        let blockEnd = cursor.addingTimeInterval(Double(blockMinutes) * 60)
                        generatedEntries.append(ScheduleEntry(
                            id: UUID(),
                            typeId: focusTypeId,
                            startTime: cursor,
                            endTime: blockEnd,
                            source: .generated
                        ))
                        cursor = blockEnd
                        remainingFocusMinutes -= blockMinutes
                        lastWasFocus = true
                        continue
                    }
                }

                // No more focus time — fill remaining with breaks (one at a time)
                if breakQueueIndex < breakQueue.count {
                    let (breakTypeId, breakMinutes) = breakQueue[breakQueueIndex]
                    let actualMinutes = min(breakMinutes, availableMinutes)
                    if actualMinutes >= 5 {
                        let breakEnd = cursor.addingTimeInterval(Double(actualMinutes) * 60)
                        generatedEntries.append(ScheduleEntry(
                            id: UUID(),
                            typeId: breakTypeId,
                            startTime: cursor,
                            endTime: breakEnd,
                            source: .generated
                        ))
                        cursor = breakEnd
                        breakQueueIndex += 1
                        lastWasFocus = false
                        continue
                    }
                }

                break
            }
        }

        // Combine and sort all entries
        var allEntries = eventEntries + generatedEntries
        allEntries.sort { $0.startTime < $1.startTime }

        return DaySchedule(
            entries: allEntries,
            generatedAt: Date(),
            dayDate: DailyStats.todayKey()
        )
    }

    // MARK: - Helpers

    private struct TimeSlot {
        let start: Date
        let end: Date
        var durationMinutes: Int { Int(end.timeIntervalSince(start) / 60) }
    }

    private static func findFreeSlots(from start: Date, to end: Date, events: [ScheduleEntry]) -> [TimeSlot] {
        var slots: [TimeSlot] = []
        var cursor = start

        let sorted = events.sorted { $0.startTime < $1.startTime }
        for event in sorted {
            if event.startTime > cursor {
                let slot = TimeSlot(start: cursor, end: event.startTime)
                if slot.durationMinutes >= 5 {
                    slots.append(slot)
                }
            }
            cursor = max(cursor, event.endTime)
        }

        if cursor < end {
            let slot = TimeSlot(start: cursor, end: end)
            if slot.durationMinutes >= 5 {
                slots.append(slot)
            }
        }

        return slots
    }

    private static func findBestSlotForLunch(slots: [TimeSlot], target: Date, durationMinutes: Int) -> (Int, Date)? {
        let duration = Double(durationMinutes) * 60
        var bestSlotIndex: Int?
        var bestStart: Date?
        var bestDistance: TimeInterval = .infinity

        for (index, slot) in slots.enumerated() {
            guard slot.durationMinutes >= durationMinutes else { continue }

            // Try to place lunch as close to the target as possible within this slot
            let earliestStart = slot.start
            let latestStart = slot.end.addingTimeInterval(-duration)
            let idealStart = max(earliestStart, min(target, latestStart))
            let distance = abs(idealStart.timeIntervalSince(target))

            if distance < bestDistance {
                bestDistance = distance
                bestSlotIndex = index
                bestStart = roundUp(idealStart)
            }
        }

        if let index = bestSlotIndex, let start = bestStart {
            return (index, start)
        }
        return nil
    }

    private static func splitSlot(slots: [TimeSlot], at index: Int, removing range: ClosedRange<Date>) -> [TimeSlot] {
        var result: [TimeSlot] = []
        for (i, slot) in slots.enumerated() {
            if i == index {
                // Before the removed range
                if slot.start < range.lowerBound {
                    let before = TimeSlot(start: slot.start, end: range.lowerBound)
                    if before.durationMinutes >= 5 { result.append(before) }
                }
                // After the removed range
                if range.upperBound < slot.end {
                    let after = TimeSlot(start: range.upperBound, end: slot.end)
                    if after.durationMinutes >= 5 { result.append(after) }
                }
            } else {
                result.append(slot)
            }
        }
        return result
    }

    /// Build a flat queue of individual break sessions, interleaving types
    /// e.g. [active 10, stretch 10, relax 10, active 10, active 10] for 30/10/10 goals
    private static func buildBreakQueue(from goals: [GoalInput]) -> [(typeId: String, minutes: Int)] {
        guard !goals.isEmpty else { return [] }

        // Split each goal into individual break-sized blocks (10 min each)
        let blockSize = 10
        var buckets: [(typeId: String, blocks: Int, perBlock: Int)] = []
        for goal in goals {
            let count = max(1, goal.remainingMinutes / blockSize)
            let perBlock = goal.remainingMinutes / count
            buckets.append((goal.typeId, count, perBlock))
        }

        // Interleave: round-robin through types until all are exhausted
        var queue: [(typeId: String, minutes: Int)] = []
        var remaining = buckets.map { $0.blocks }
        while remaining.contains(where: { $0 > 0 }) {
            for (i, bucket) in buckets.enumerated() {
                if remaining[i] > 0 {
                    queue.append((bucket.typeId, bucket.perBlock))
                    remaining[i] -= 1
                }
            }
        }
        return queue
    }

    private static func roundUp(_ date: Date) -> Date {
        let calendar = Calendar.current
        let minute = calendar.component(.minute, from: date)
        let remainder = minute % 5
        if remainder == 0 { return date }
        let minutesToAdd = 5 - remainder
        return calendar.date(byAdding: .minute, value: minutesToAdd, to: date)
            .map { calendar.date(bySetting: .second, value: 0, of: $0) ?? $0 } ?? date
    }
}

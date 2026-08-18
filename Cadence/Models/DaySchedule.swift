import Foundation

struct ScheduleEntry: Identifiable, Codable, Equatable {
    let id: UUID
    var typeId: String
    var startTime: Date
    var endTime: Date
    var source: EntrySource
    /// Calendar event title (only for .calendarEvent entries)
    var eventTitle: String?
    /// Stable EventKit identifier (only for .calendarEvent entries). Older
    /// persisted schedules decode this as nil.
    var calendarEventIdentifier: String? = nil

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

    // MARK: - Editing

    /// Move a generated entry so it appears immediately before another entry.
    /// Pass `beforeID == nil` to append at the end. Only generated entries
    /// after `lockedThroughIndex` can be moved. After reordering, the moved
    /// entry stays pinned at its new position and the other generated
    /// entries flow into the remaining gaps in their current array order —
    /// so dropping an entry later frees its old slot to be filled.
    @discardableResult
    mutating func reorderEntry(id sourceID: UUID, beforeID: UUID?, lockedThroughIndex: Int, endOfDay: Date) -> Bool {
        guard let src = entries.firstIndex(where: { $0.id == sourceID }) else { return false }
        guard entries[src].source == .generated else { return false }
        guard src > lockedThroughIndex else { return false }

        var target: Int
        if let beforeID, let tgt = entries.firstIndex(where: { $0.id == beforeID }) {
            target = tgt
            guard target > lockedThroughIndex else { return false }
            if target == src || target == src + 1 { return false }
        } else {
            target = entries.count
        }

        let item = entries.remove(at: src)
        if target > src { target -= 1 }
        entries.insert(item, at: target)

        computeAndPinDraggedEntry(sourceID, lockedThroughIndex: lockedThroughIndex, endOfDay: endOfDay)
        return true
    }

    /// Pin the entry with `pinnedID` at its current `startTime` / `endTime`,
    /// then flow all other generated entries in the working range (after
    /// `lockedThroughIndex`) into the free gaps in their current array order.
    /// Calendar events stay fixed. Entries that don't fit anywhere get
    /// dropped.
    mutating func repackFillingGaps(pinnedID: UUID, lockedThroughIndex: Int, endOfDay: Date) {
        let baseline: Date
        if lockedThroughIndex >= 0 && lockedThroughIndex < entries.count {
            baseline = entries[lockedThroughIndex].endTime
        } else {
            baseline = Date()
        }

        let workingRange = (lockedThroughIndex + 1)..<entries.count
        guard !workingRange.isEmpty else { return }

        let calendarEventsAfter = entries[workingRange]
            .filter { $0.source == .calendarEvent }
            .sorted { $0.startTime < $1.startTime }

        guard let pinnedIdx = entries.firstIndex(where: { $0.id == pinnedID }) else { return }
        let pinnedEntry = entries[pinnedIdx]

        // The pinned entry might itself be a calendar event (e.g. user said a
        // meeting started early). Make sure we don't list it twice.
        let calendarEventsExcludingPinned = calendarEventsAfter.filter { $0.id != pinnedID }
        let fixedAfter = (calendarEventsExcludingPinned + [pinnedEntry]).sorted { $0.startTime < $1.startTime }
        var freeSlots: [(start: Date, end: Date)] = []
        var c = baseline
        for fixed in fixedAfter {
            if fixed.startTime > c {
                freeSlots.append((c, fixed.startTime))
            }
            c = max(c, fixed.endTime)
        }
        if c < endOfDay {
            freeSlots.append((c, endOfDay))
        }

        // Flexible = everything generated in the working range except pinned.
        var flexible = entries[workingRange].filter { $0.source == .generated && $0.id != pinnedID }

        var slotIdx = 0
        var slotCursor = freeSlots.first?.start ?? endOfDay
        for i in flexible.indices {
            let duration = flexible[i].durationSeconds
            var placed = false
            while slotIdx < freeSlots.count {
                let slot = freeSlots[slotIdx]
                if slot.end.timeIntervalSince(slotCursor) >= duration {
                    flexible[i].startTime = slotCursor
                    flexible[i].endTime = slotCursor.addingTimeInterval(duration)
                    slotCursor = flexible[i].endTime
                    placed = true
                    break
                } else {
                    slotIdx += 1
                    slotCursor = slotIdx < freeSlots.count ? freeSlots[slotIdx].start : endOfDay
                }
            }
            if !placed {
                flexible[i].startTime = endOfDay
                flexible[i].endTime = endOfDay
            }
        }

        let prefix = Array(entries[0..<max(0, lockedThroughIndex + 1)])
        let placedFlexible = flexible.filter { $0.startTime < endOfDay }
        var merged: [ScheduleEntry] = []
        merged.append(pinnedEntry)
        merged.append(contentsOf: placedFlexible)
        merged.append(contentsOf: calendarEventsExcludingPinned)
        merged.sort { $0.startTime < $1.startTime }

        entries = prefix + merged
    }

    /// Drag-and-drop: compute the dragged entry's new time greedily from the
    /// baseline (jumping calendar events), set it, then fill remaining gaps
    /// with the other generated entries.
    mutating func computeAndPinDraggedEntry(_ pinnedID: UUID, lockedThroughIndex: Int, endOfDay: Date) {
        let baseline: Date
        if lockedThroughIndex >= 0 && lockedThroughIndex < entries.count {
            baseline = entries[lockedThroughIndex].endTime
        } else {
            baseline = Date()
        }
        let workingRange = (lockedThroughIndex + 1)..<entries.count
        guard !workingRange.isEmpty else { return }
        let calendarEventsAfter = entries[workingRange]
            .filter { $0.source == .calendarEvent }
            .sorted { $0.startTime < $1.startTime }

        var pinnedStart: Date?
        var cursor = baseline
        for i in workingRange {
            let item = entries[i]
            if item.source == .calendarEvent {
                cursor = max(cursor, item.endTime)
                continue
            }
            let duration = item.durationSeconds
            var start = cursor
            while let conflict = calendarEventsAfter.first(where: { $0.startTime < start.addingTimeInterval(duration) && $0.endTime > start }) {
                start = conflict.endTime
            }
            if item.id == pinnedID {
                pinnedStart = start
                break
            }
            cursor = start.addingTimeInterval(duration)
        }
        guard let pinnedStartTime = pinnedStart,
              let pinnedIdx = entries.firstIndex(where: { $0.id == pinnedID }) else { return }
        let pinnedDuration = entries[pinnedIdx].durationSeconds
        entries[pinnedIdx].startTime = pinnedStartTime
        entries[pinnedIdx].endTime = pinnedStartTime.addingTimeInterval(pinnedDuration)

        repackFillingGaps(pinnedID: pinnedID, lockedThroughIndex: lockedThroughIndex, endOfDay: endOfDay)
    }

    /// Applies a user edit to one entry, then reflows other generated entries
    /// into the remaining free slots so any gap created by the edit gets
    /// filled when possible. Calendar events stay fixed.
    @discardableResult
    mutating func applyEdit(id: UUID, typeId: String?, start: Date, end: Date, lockedThroughIndex: Int, endOfDay: Date) -> Bool {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return false }
        guard entries[idx].source == .generated else { return false }
        guard end > start else { return false }
        entries[idx].startTime = start
        entries[idx].endTime = end
        if let typeId { entries[idx].typeId = typeId }
        repackFillingGaps(pinnedID: id, lockedThroughIndex: lockedThroughIndex, endOfDay: endOfDay)
        return true
    }

    /// Re-position all generated entries strictly after `anchorIndex` so each
    /// starts at the previous packed entry's end, jumping over any calendar
    /// events that would overlap. Drops anything that runs past `endOfDay`.
    /// Pass `anchorIndex = -1` to repack the whole day starting from `Date()`.
    mutating func repackGenerated(after anchorIndex: Int, endOfDay: Date) {
        // Baseline time to start packing from.
        let anchorEnd: Date
        if anchorIndex >= 0 && anchorIndex < entries.count {
            anchorEnd = entries[anchorIndex].endTime
        } else {
            anchorEnd = Date()
        }
        // Snapshot calendar events that are after the anchor — they're fixed anchors.
        let fixedEvents = entries
            .filter { $0.source == .calendarEvent && $0.endTime > anchorEnd }
            .sorted { $0.startTime < $1.startTime }

        // Walk the array beyond the anchor and repack generated entries in their
        // current sequence. Calendar events keep their original times.
        var cursor = anchorEnd
        let firstIndex = max(0, anchorIndex + 1)
        for i in firstIndex..<entries.count {
            if entries[i].source == .calendarEvent {
                cursor = max(cursor, entries[i].endTime)
                continue
            }
            let duration = entries[i].durationSeconds
            var start = cursor
            // Push past any calendar event that overlaps the proposed slot.
            while let conflict = fixedEvents.first(where: { $0.startTime < start.addingTimeInterval(duration) && $0.endTime > start }) {
                start = conflict.endTime
            }
            let end = start.addingTimeInterval(duration)
            entries[i].startTime = start
            entries[i].endTime = end
            cursor = end
        }

        // Drop generated entries that no longer fit before end-of-day.
        entries.removeAll { entry in
            entry.source == .generated && entry.startTime >= endOfDay
        }
        // Truncate any that would cross the boundary.
        for i in entries.indices where entries[i].source == .generated && entries[i].endTime > endOfDay {
            entries[i].endTime = endOfDay
        }

        // Sort to keep visual order after any shuffling.
        entries.sort { $0.startTime < $1.startTime }
        // Re-establish currentIndex relative to sorted order (best-effort: keep
        // the same entry highlighted if it still exists).
    }
}

import SwiftUI

enum ClockEventKind: Equatable {
    case calendar
    case planned
    case completed
    case active

    var accessibilityLabel: String {
        switch self {
        case .calendar: "Calendar event"
        case .planned: "Planned session"
        case .completed: "Completed session"
        case .active: "Active session"
        }
    }
}

struct ClockEvent: Identifiable {
    let id: String
    let title: String
    let icon: String
    let startTime: Date
    let endTime: Date
    let color: Color
    let kind: ClockEventKind
    let scheduleEntryID: UUID?
    /// Whether this is a focus / meeting-focus session (drives the arc colour).
    var isFocus: Bool = false

    var durationMinutes: Int {
        max(1, Int(endTime.timeIntervalSince(startTime) / 60))
    }
}

/// Session typeIds treated as "focus" for the two-colour clock ring.
private let focusTypeIds: Set<String> = ["focus", "meeting_focus", "meeting"]

func isFocusType(typeId: String, config: SessionTypeConfig?) -> Bool {
    config?.mode == .focus || focusTypeIds.contains(typeId)
}

struct ClockAllDayEvent: Identifiable {
    let id: String
    let title: String
    let color: Color
}

struct ClockEventLayout: Identifiable {
    let event: ClockEvent
    let lane: Int

    var id: String { event.id }
}

enum ClockTimeline {
    static func events(for state: AppState, at now: Date) -> [ClockEvent] {
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: now)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? now.addingTimeInterval(86_400)
        var result: [ClockEvent] = []

        for logged in state.statsStore.today.sessionLog
        where logged.endDate > dayStart && logged.startDate < dayEnd {
            let config = state.sessionTypeStore.config(for: logged.category)
            let fallback = SessionTypeConfig.legacyDefaults[logged.category]
            result.append(ClockEvent(
                id: "completed-\(logged.id.uuidString)",
                title: config?.name ?? fallback?.name ?? logged.category.capitalized,
                icon: config?.icon ?? fallback?.icon ?? "checkmark",
                startTime: max(logged.startDate, dayStart),
                endTime: min(logged.endDate, dayEnd),
                color: config?.color ?? fallback?.color.color ?? .secondary,
                kind: .completed,
                scheduleEntryID: nil,
                isFocus: isFocusType(typeId: logged.category, config: config)
            ))
        }

        let activeCalendarIdentifier = state.activeSession?.typeId == "meeting"
            ? state.waitingForEvent?.calendarEventIdentifier
            : nil

        for event in state.calendarService.timedEventsToday
        where event.endDate > dayStart && event.startDate < dayEnd {
            let eventIdentifier = event.eventIdentifier ?? event.calendarItemIdentifier
            guard eventIdentifier != activeCalendarIdentifier else { continue }
            let scheduleEntryID = state.daySchedule?.entries.first {
                $0.source == .calendarEvent && $0.calendarEventIdentifier == eventIdentifier
            }?.id
            result.append(ClockEvent(
                id: "calendar-\(eventIdentifier)",
                title: event.title?.isEmpty == false ? event.title! : "Calendar event",
                icon: "calendar",
                startTime: max(event.startDate, dayStart),
                endTime: min(event.endDate, dayEnd),
                color: Color(cgColor: event.calendar.cgColor),
                kind: .calendar,
                scheduleEntryID: scheduleEntryID
            ))
        }

        if let schedule = state.daySchedule {
            for (index, entry) in schedule.entries.enumerated()
            where entry.source == .generated && entry.endTime > now && entry.startTime < dayEnd {
                if state.activeSession != nil && state.isAutoModeRunning && index == schedule.currentIndex {
                    continue
                }
                let config = state.sessionTypeStore.config(for: entry.typeId)
                result.append(ClockEvent(
                    id: "planned-\(entry.id.uuidString)",
                    title: config?.name ?? entry.typeId.capitalized,
                    icon: config?.icon ?? "clock",
                    startTime: max(entry.startTime, dayStart),
                    endTime: min(entry.endTime, dayEnd),
                    color: config?.color ?? .blue,
                    kind: .planned,
                    scheduleEntryID: entry.id,
                    isFocus: isFocusType(typeId: entry.typeId, config: config)
                ))
            }
        }

        if let session = state.activeSession {
            let config = state.sessionTypeStore.config(for: session.typeId)
            let legacy = SessionTypeConfig.legacyDefaults[session.typeId]
            let title = session.typeId == "meeting"
                ? state.waitingForEvent?.eventTitle ?? "Meeting"
                : config?.name ?? legacy?.name ?? session.typeId.capitalized
            // Grow the arc with elapsed time: it starts as a dot at the session
            // start and extends only to "now", not the projected end time.
            result.append(ClockEvent(
                id: "active-\(Int(session.startDate.timeIntervalSince1970))",
                title: title,
                icon: session.typeId == "meeting" ? "calendar" : config?.icon ?? legacy?.icon ?? "clock",
                startTime: max(session.startDate, dayStart),
                endTime: min(now, dayEnd),
                color: config?.color ?? legacy?.color.color ?? .cyan,
                kind: .active,
                scheduleEntryID: nil,
                isFocus: isFocusType(typeId: session.typeId, config: config)
            ))
        }

        return result.sorted {
            if $0.startTime == $1.startTime { return $0.endTime < $1.endTime }
            return $0.startTime < $1.startTime
        }
    }

    static func allDayEvents(for state: AppState) -> [ClockAllDayEvent] {
        state.calendarService.allDayEventsToday.map { event in
            ClockAllDayEvent(
                id: event.eventIdentifier ?? event.calendarItemIdentifier,
                title: event.title?.isEmpty == false ? event.title! : "All-day event",
                color: Color(cgColor: event.calendar.cgColor)
            )
        }
    }

    static func layouts(for events: [ClockEvent], maximumLanes: Int = 5) -> [ClockEventLayout] {
        guard maximumLanes > 0 else { return [] }
        var laneEnds = Array(repeating: Date.distantPast, count: maximumLanes)
        var layouts: [ClockEventLayout] = []

        for event in events.sorted(by: { $0.startTime < $1.startTime }) {
            let preferred: [Int]
            if event.kind == .calendar {
                preferred = Array(0..<min(2, maximumLanes))
            } else {
                preferred = Array(min(2, maximumLanes - 1)..<maximumLanes)
            }
            let candidates = preferred.isEmpty ? Array(0..<maximumLanes) : preferred
            let lane = candidates.first(where: { laneEnds[$0] <= event.startTime })
                ?? candidates.min(by: { laneEnds[$0] < laneEnds[$1] })
                ?? 0
            laneEnds[lane] = max(laneEnds[lane], event.endTime)
            layouts.append(ClockEventLayout(event: event, lane: lane))
        }
        return layouts
    }
}

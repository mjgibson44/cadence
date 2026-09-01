import EventKit
import Foundation

@Observable
final class CalendarService {
    private(set) var nextEvent: EKEvent?
    private(set) var currentOrImminentEvent: EKEvent?
    private(set) var untilEndOfEvent: EKEvent?
    private(set) var authorizationStatus: EKAuthorizationStatus = .notDetermined
    private(set) var minutesUntilNextEvent: Int?
    private(set) var minutesUntilCurrentEventEnds: Int?
    private(set) var minutesUntilEndOfEvent: Int?
    /// Complete local-day snapshots used by the radial clock. Timed events
    /// include past entries; all-day entries are kept separate because they
    /// should be visible without blocking auto-mode scheduling.
    private(set) var timedEventsToday: [EKEvent] = []
    private(set) var allDayEventsToday: [EKEvent] = []

    private let store = EKEventStore()
    private var refreshTimer: Timer?

    /// Fires whenever the set of today's upcoming events changes (additions,
    /// removals, or time edits). Skipped on initial population.
    var onTodayEventsChanged: (() -> Void)?
    private var lastEventsSignature: String?

    private static let selectedCalendarsKey = "cadence.selectedCalendarIDs"
    /// Calendar identifiers the user has opted in to. Empty means "use all".
    private(set) var selectedCalendarIDs: Set<String> = Set(
        UserDefaults.standard.stringArray(forKey: "cadence.selectedCalendarIDs") ?? []
    )

    var hasAccess: Bool {
        authorizationStatus == .fullAccess
    }

    func requestAccess() async {
        do {
            let granted = try await store.requestFullAccessToEvents()
            await MainActor.run {
                authorizationStatus = granted ? .fullAccess : .denied
                if granted { refreshNextEvent() }
            }
        } catch {
            await MainActor.run {
                authorizationStatus = .denied
            }
        }
        startObserving()
    }

    func refreshNextEvent() {
        guard hasAccess else { return }

        let now = Date()
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: now)
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? now.addingTimeInterval(24 * 3600)
        let predicate = store.predicateForEvents(withStart: startOfDay, end: endOfDay, calendars: selectedCalendarsFilter())
        let allEvents = store.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
        timedEventsToday = allEvents.filter { !$0.isAllDay }
        allDayEventsToday = allEvents.filter(\.isAllDay)
        let events = timedEventsToday.filter { $0.endDate > now }

        // Detect changes to the upcoming-events set for callers (auto mode).
        let signature = events
            .map { "\($0.eventIdentifier ?? "")|\(Int($0.startDate.timeIntervalSince1970))|\(Int($0.endDate.timeIntervalSince1970))" }
            .joined(separator: ",")
        if let previous = lastEventsSignature, previous != signature {
            onTodayEventsChanged?()
        }
        lastEventsSignature = signature

        // Find the next upcoming event
        nextEvent = events.first { $0.startDate > now }

        if let nextEvent {
            let seconds = nextEvent.startDate.timeIntervalSince(now)
            minutesUntilNextEvent = max(0, Int(seconds / 60))
        } else {
            minutesUntilNextEvent = nil
        }

        // Find current event (in progress) or one starting within 5 minutes
        let imminentThreshold: TimeInterval = 5 * 60
        currentOrImminentEvent = events.first { event in
            let startsIn = event.startDate.timeIntervalSince(now)
            let endsIn = event.endDate.timeIntervalSince(now)
            // Currently in the event, or starts within 5 minutes
            return endsIn > 0 && startsIn < imminentThreshold
        }

        if let currentOrImminentEvent {
            let seconds = currentOrImminentEvent.endDate.timeIntervalSince(now)
            minutesUntilCurrentEventEnds = max(0, Int(seconds / 60))
        } else {
            minutesUntilCurrentEventEnds = nil
        }

        // "Until end of" logic: if current event ends within 5 minutes,
        // roll over to the next event; hide if there's no next event
        let rolloverThreshold: TimeInterval = 5 * 60
        if let current = currentOrImminentEvent {
            let endsIn = current.endDate.timeIntervalSince(now)
            if endsIn <= rolloverThreshold, let next = nextEvent {
                // Current event almost over — use next event instead
                untilEndOfEvent = next
                let nextEndSeconds = next.endDate.timeIntervalSince(now)
                minutesUntilEndOfEvent = max(0, Int(nextEndSeconds / 60))
            } else if endsIn <= rolloverThreshold {
                // Current event almost over, no next event — hide option
                untilEndOfEvent = nil
                minutesUntilEndOfEvent = nil
            } else {
                // Current event has time left — use it
                untilEndOfEvent = current
                minutesUntilEndOfEvent = max(0, Int(endsIn / 60))
            }
        } else {
            untilEndOfEvent = nil
            minutesUntilEndOfEvent = nil
        }
    }

    /// Duration in seconds until the next event, minus the buffer
    var durationUntilNextEvent: TimeInterval? {
        guard let nextEvent else { return nil }
        let raw = nextEvent.startDate.timeIntervalSince(Date())
        let buffered = raw - Constants.Duration.nextEventBuffer
        return buffered > 60 ? buffered : nil // At least 1 minute
    }

    var durationUntilCurrentEventEnds: TimeInterval? {
        guard let event = currentOrImminentEvent else { return nil }
        let seconds = event.endDate.timeIntervalSince(Date())
        return seconds > 60 ? seconds : nil
    }

    var durationUntilEndOfEvent: TimeInterval? {
        guard let event = untilEndOfEvent else { return nil }
        let seconds = event.endDate.timeIntervalSince(Date())
        return seconds > 60 ? seconds : nil
    }

    /// Today's timed events as plain spans, for the Day grid's placeholder —
    /// the whole day, past entries included, so the grid can decide for itself
    /// which of them it still has room to draw.
    func todayEventSpans() -> [(start: Date, end: Date)] {
        timedEventsToday.map { (start: $0.startDate, end: $0.endDate) }
    }

    /// Returns all non-all-day events from now to end of day, sorted by start time.
    /// The full-day snapshot remains available in `timedEventsToday` for the clock.
    func fetchAllEventsToday() -> [EKEvent] {
        guard hasAccess else { return [] }
        let now = Date()
        if timedEventsToday.isEmpty {
            refreshNextEvent()
        }
        return timedEventsToday.filter { $0.endDate > now }
    }

    // MARK: - Calendar selection

    /// All event calendars the user has, sorted by source then title.
    func availableCalendars() -> [EKCalendar] {
        guard hasAccess else { return [] }
        return store.calendars(for: .event).sorted {
            if $0.source.title != $1.source.title {
                return $0.source.title < $1.source.title
            }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
    }

    func isCalendarEnabled(_ calendar: EKCalendar) -> Bool {
        // Empty selection means "all calendars" (default behavior).
        selectedCalendarIDs.isEmpty || selectedCalendarIDs.contains(calendar.calendarIdentifier)
    }

    func toggleCalendar(_ calendar: EKCalendar) {
        let allIDs = availableCalendars().map { $0.calendarIdentifier }
        var current = selectedCalendarIDs.isEmpty ? Set(allIDs) : selectedCalendarIDs
        if current.contains(calendar.calendarIdentifier) {
            current.remove(calendar.calendarIdentifier)
        } else {
            current.insert(calendar.calendarIdentifier)
        }
        // If the user re-selected every calendar, collapse back to "all" so
        // newly added calendars get included automatically.
        if current.count == allIDs.count {
            selectedCalendarIDs = []
        } else {
            selectedCalendarIDs = current
        }
        persistSelection()
        refreshNextEvent()
    }

    private func persistSelection() {
        UserDefaults.standard.set(Array(selectedCalendarIDs), forKey: Self.selectedCalendarsKey)
    }

    /// Returns the array of EKCalendars to pass to `predicateForEvents`, or
    /// nil to mean "all calendars". Filters out stale identifiers.
    private func selectedCalendarsFilter() -> [EKCalendar]? {
        guard !selectedCalendarIDs.isEmpty else { return nil }
        let filtered = store.calendars(for: .event).filter {
            selectedCalendarIDs.contains($0.calendarIdentifier)
        }
        return filtered.isEmpty ? nil : filtered
    }

    func startPeriodicRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.refreshNextEvent()
        }
    }

    func stopPeriodicRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    private func startObserving() {
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: store,
            queue: .main
        ) { [weak self] _ in
            self?.refreshNextEvent()
        }
    }
}

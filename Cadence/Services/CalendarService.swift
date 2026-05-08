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

    private let store = EKEventStore()
    private var refreshTimer: Timer?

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
        let endOfDay = Calendar.current.date(bySettingHour: 23, minute: 59, second: 59, of: now) ?? now.addingTimeInterval(24 * 3600)
        let predicate = store.predicateForEvents(withStart: now, end: endOfDay, calendars: nil)
        let events = store.events(matching: predicate)
            .filter { !$0.isAllDay }
            .sorted { $0.startDate < $1.startDate }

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

    /// Returns all non-all-day events from now to end of day, sorted by start time
    func fetchAllEventsToday() -> [EKEvent] {
        guard hasAccess else { return [] }
        let now = Date()
        let endOfDay = Calendar.current.date(bySettingHour: 23, minute: 59, second: 59, of: now) ?? now.addingTimeInterval(24 * 3600)
        let predicate = store.predicateForEvents(withStart: now, end: endOfDay, calendars: nil)
        return store.events(matching: predicate)
            .filter { !$0.isAllDay }
            .sorted { $0.startDate < $1.startDate }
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

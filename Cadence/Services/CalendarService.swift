import EventKit
import Foundation

/// A timed event from today's calendar, with what it means for the day. Wraps
/// the `EKEvent` rather than copying out of it, and mirrors the three
/// properties callers read, so a call site that only wants a title or a time
/// reads the same as it did against the raw event.
struct ClassifiedEvent {
    let event: EKEvent
    let kind: CalendarEventKind
    /// A meeting room is booked for it — a hint, never proof, that you'll be
    /// in the office.
    var hasRoom = false

    var title: String? { event.title }
    var startDate: Date { event.startDate }
    var endDate: Date { event.endDate }
}

/// A timed event today that isn't in the plan, and why.
struct SkippedEvent: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let reason: String
    /// Teaching it a kind would bring it in.
    let isTeachable: Bool
}

@Observable
final class CalendarService {
    private(set) var nextEvent: ClassifiedEvent?
    private(set) var currentOrImminentEvent: ClassifiedEvent?
    private(set) var untilEndOfEvent: ClassifiedEvent?
    private(set) var authorizationStatus: EKAuthorizationStatus = .notDetermined
    private(set) var minutesUntilNextEvent: Int?
    private(set) var minutesUntilCurrentEventEnds: Int?
    private(set) var minutesUntilEndOfEvent: Int?
    /// Today's timed events that take up your time, past ones included, each
    /// with what it is. Declined, cancelled and free events, and anything on
    /// a calendar you've said not to use, are already gone.
    private(set) var eventsToday: [ClassifiedEvent] = []
    /// All-day entries are kept separate because they should be visible
    /// without blocking any time.
    private(set) var allDayEventsToday: [EKEvent] = []
    /// Today's timed events left out of the plan, each with its reason.
    private(set) var skippedToday: [SkippedEvent] = []

    private let store = EKEventStore()
    private var refreshTimer: Timer?
    private var isObserving = false

    /// Fires whenever the set of today's upcoming events changes (additions,
    /// removals, or time edits). Skipped on initial population.
    var onTodayEventsChanged: (() -> Void)?
    private var lastEventsSignature: String?

    private static let titleRulesKey = "cadence.calendarTitleRules"
    /// What you've said events are, by `EventClassifier.ruleKey` of their
    /// title — so correcting a recurring title once corrects every one.
    private(set) var titleRules: [String: CalendarEventKind] = {
        let raw = UserDefaults.standard.dictionary(forKey: "cadence.calendarTitleRules") as? [String: String] ?? [:]
        return raw.compactMapValues(CalendarEventKind.init(rawValue:))
    }()

    private static let rolesKey = "cadence.calendarRoles"
    /// Roles you've chosen, by calendar identifier. A calendar with none gets
    /// its guessed role, so a calendar added later arrives already sorted.
    private(set) var chosenRoles: [String: CalendarRole] = {
        let raw = UserDefaults.standard.dictionary(forKey: "cadence.calendarRoles") as? [String: String] ?? [:]
        return raw.compactMapValues(CalendarRole.init(rawValue:))
    }()

    /// The on/off selection roles replaced — calendar identifiers switched on,
    /// empty meaning all. Read, never written: a calendar switched off there
    /// reads as "Don't use" until it's given a role, so nobody's calendars
    /// come back on by upgrading.
    private let legacySelection = Set(
        UserDefaults.standard.stringArray(forKey: "cadence.selectedCalendarIDs") ?? []
    )

    var hasAccess: Bool {
        #if DEBUG
        if isDemo { return true }
        #endif
        return authorizationStatus == .fullAccess
    }

    #if DEBUG
    /// Showing `ScreenshotDemo`'s made-up meetings: the real calendar is
    /// never read.
    private var isDemo = false

    func useDemoEvents(_ events: [ClassifiedEvent], now: Date = Date()) {
        isDemo = true
        eventsToday = events
        nextEvent = events.first { $0.startDate > now }
    }
    #endif

    func requestAccess() async {
        #if DEBUG
        if isDemo { return }
        #endif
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
        #if DEBUG
        if isDemo { return }
        #endif
        guard hasAccess else { return }

        let now = Date()
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: now)
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? now.addingTimeInterval(24 * 3600)
        // Every calendar, including those set to Don't use: their events stay
        // out of the plan either way, but read, they can be listed as left out
        // and why — rather than simply never appearing.
        let calendars = store.calendars(for: .event)
        let allEvents = calendars.isEmpty ? [] : store.events(
            matching: store.predicateForEvents(withStart: startOfDay, end: endOfDay, calendars: calendars)
        ).sorted { $0.startDate < $1.startDate }

        var kept: [ClassifiedEvent] = []
        var skipped: [SkippedEvent] = []
        for event in allEvents where !event.isAllDay {
            let facts = facts(for: event)
            let kind = EventClassifier.classify(facts)
            if kind != .ignored {
                kept.append(ClassifiedEvent(event: event, kind: kind, hasRoom: facts.hasRoom))
            } else if let reason = EventClassifier.whyIgnored(facts) {
                skipped.append(SkippedEvent(
                    id: "\(event.eventIdentifier ?? "")|\(event.startDate.timeIntervalSince1970)",
                    title: event.title ?? "Untitled event", start: event.startDate, end: event.endDate,
                    reason: reason, isTeachable: EventClassifier.isTeachable(facts)))
            }
        }
        eventsToday = kept
        skippedToday = skipped
        allDayEventsToday = allEvents.filter { $0.isAllDay && $0.calendar.map(role(for:)) != .ignore }
        let events = eventsToday.filter { $0.endDate > now }

        // Detect changes to the upcoming-events set for callers (auto mode).
        let signature = events
            .map { "\($0.event.eventIdentifier ?? "")|\(Int($0.startDate.timeIntervalSince1970))|\(Int($0.endDate.timeIntervalSince1970))|\($0.kind.rawValue)" }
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

    /// Asks the calendar accounts for anything new — a Google event added a
    /// minute ago may not have reached this Mac yet — then reads today again.
    func refreshFromSources() {
        #if DEBUG
        if isDemo { return }
        #endif
        guard hasAccess else { return }
        store.refreshSourcesIfNecessary()
        refreshNextEvent()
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
    func todayEventSpans() -> [DayTimeline.CalendarSpan] {
        eventsToday.map { DayTimeline.CalendarSpan(start: $0.startDate, end: $0.endDate, kind: $0.kind) }
    }

    // MARK: - Classification

    private func facts(for event: EKEvent) -> CalendarEventFacts {
        let role = event.calendar.map(role(for:)) ?? .work
        let attendees = event.attendees ?? []
        let response: CalendarEventFacts.Response
        switch attendees.first(where: \.isCurrentUser)?.participantStatus {
        case .accepted: response = .accepted
        case .declined: response = .declined
        case .tentative: response = .tentative
        case .pending: response = .pending
        default: response = .none
        }
        return CalendarEventFacts(
            title: event.title ?? "",
            location: event.location ?? "",
            notes: event.notes ?? "",
            url: event.url?.absoluteString ?? "",
            role: role,
            hasPlace: event.structuredLocation?.geoLocation != nil,
            isFree: event.availability == .free,
            isCanceled: event.status == .canceled,
            myResponse: response,
            otherPeople: attendees.filter {
                !$0.isCurrentUser && $0.participantType != .room && $0.participantType != .resource
            }.count,
            hasRoom: attendees.contains { $0.participantType == .room },
            taughtKind: titleRules[EventClassifier.ruleKey(for: event.title ?? "")]
        )
    }

    /// Teaches what events titled like this are; nil forgets it.
    func teach(_ kind: CalendarEventKind?, forTitle title: String) {
        let key = EventClassifier.ruleKey(for: title)
        guard !key.isEmpty else { return }
        titleRules[key] = kind
        UserDefaults.standard.set(titleRules.mapValues(\.rawValue), forKey: Self.titleRulesKey)
        refreshNextEvent()
    }

    /// Forgets a taught answer by its key, from the list in Settings.
    func forgetRule(_ key: String) {
        titleRules[key] = nil
        UserDefaults.standard.set(titleRules.mapValues(\.rawValue), forKey: Self.titleRulesKey)
        refreshNextEvent()
    }

    // MARK: - Calendar roles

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

    /// The role a calendar plays: the one you chose, else what it was switched
    /// to before roles existed, else the best guess.
    func role(for calendar: EKCalendar) -> CalendarRole {
        if let chosen = chosenRoles[calendar.calendarIdentifier] { return chosen }
        if !legacySelection.isEmpty && !legacySelection.contains(calendar.calendarIdentifier) {
            return .ignore
        }
        return CalendarRole.guess(for: Self.info(for: calendar))
    }

    func setRole(_ role: CalendarRole, for calendar: EKCalendar) {
        chosenRoles[calendar.calendarIdentifier] = role
        UserDefaults.standard.set(chosenRoles.mapValues(\.rawValue), forKey: Self.rolesKey)
        refreshNextEvent()
    }

    private static func info(for calendar: EKCalendar) -> CalendarInfo {
        CalendarInfo(
            title: calendar.title,
            sourceTitle: calendar.source?.title ?? "",
            isReadOnly: !calendar.allowsContentModifications,
            isSubscription: calendar.type == .subscription,
            isBirthdays: calendar.type == .birthday,
            isExchange: calendar.type == .exchange,
            isICloud: calendar.source?.sourceType == .mobileMe,
            isLocal: calendar.type == .local
        )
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

    /// Once only: access is asked for from onboarding, Settings and launch,
    /// and each extra observer would be one more refresh per calendar change.
    private func startObserving() {
        guard !isObserving else { return }
        isObserving = true
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: store,
            queue: .main
        ) { [weak self] _ in
            self?.refreshNextEvent()
        }
    }
}

import SwiftUI

enum Screen {
    case starting
    case active
    case posturePrompt
    case settings
    case idleNudge
}

enum AppearanceMode: String, Codable, CaseIterable {
    case light, dark, system

    var label: String {
        switch self {
        case .light: "Light"
        case .dark: "Dark"
        case .system: "System"
        }
    }
}

/// What Cadence recommends the user do next, with a short line of context
/// explaining why ("It's been 45 min since your last break").
struct SessionSuggestion {
    let config: SessionTypeConfig
    let minutes: Int
    let reason: String?
}

@Observable
final class AppState {
    // MARK: - Navigation
    var currentScreen: Screen = .starting

    // MARK: - Unified session setup state
    var selectedTypeId: String = "focus"
    var durationMinutes: Int? = 45
    var customText: String = ""
    var untilTime: Date = AppState.nextTopOfHour()
    var isUntilTimeActive: Bool = false
    var isUntilNextEventActive: Bool = false

    // MARK: - Active session
    private(set) var activeSession: Session?

    // MARK: - Inline completion flags
    var isSessionComplete: Bool = false
    var isExtending: Bool = false
    private var completedStandingSeconds: TimeInterval = 0

    // MARK: - Posture prompt
    var suggestedPosture: PosturePhase = .stand

    // MARK: - Services
    let timerEngine = TimerEngine()
    let sitStandManager = SitStandManager()
    let calendarService = CalendarService()
    let statsStore = StatsStore()
    let sessionTypeStore = SessionTypeStore()
    let websiteBlocker = WebsiteBlocker()
    let idleNudger = IdleNudger()
    private let notificationService = NotificationService.shared

    // MARK: - Work day — the base window the radial clock spans (it stretches
    // to fit any session that starts earlier or runs later).
    var workdayStartMinutes: Int = Constants.Day.defaultWorkdayStartMinutes {
        didSet { UserDefaults.standard.set(workdayStartMinutes, forKey: "cadence.workday.startMinutes") }
    }
    var workdayEndMinutes: Int = Constants.Day.defaultWorkdayEndMinutes {
        didSet { UserDefaults.standard.set(workdayEndMinutes, forKey: "cadence.workday.endMinutes") }
    }
    // When you plan to wake and sleep — shown as sun/moon markers on the dial.
    var wakeMinutes: Int = Constants.Day.defaultWakeMinutes {
        didSet { UserDefaults.standard.set(wakeMinutes, forKey: "cadence.day.wakeMinutes") }
    }
    var sleepMinutes: Int = Constants.Day.defaultSleepMinutes {
        didSet { UserDefaults.standard.set(sleepMinutes, forKey: "cadence.day.sleepMinutes") }
    }

    // MARK: - Appearance
    var appearanceMode: AppearanceMode = .dark {
        didSet {
            UserDefaults.standard.set(appearanceMode.rawValue, forKey: "appearanceMode")
        }
    }

    var resolvedColorScheme: ColorScheme? {
        switch appearanceMode {
        case .light: .light
        case .dark: .dark
        case .system: nil
        }
    }

    // MARK: - Menu bar
    var menuBarIcon: String = "clock.fill"
    var menuBarTimerText: String? = nil

    // MARK: - Window management
    var bringWindowToFront: (() -> Void)?

    // MARK: - Meeting warning
    private var meetingWarningFired = false

    init() {
        if let raw = UserDefaults.standard.string(forKey: "appearanceMode"),
           let mode = AppearanceMode(rawValue: raw) {
            appearanceMode = mode
        }
        let storedStart = UserDefaults.standard.object(forKey: "cadence.workday.startMinutes")
        workdayStartMinutes = storedStart != nil ? UserDefaults.standard.integer(forKey: "cadence.workday.startMinutes") : Constants.Day.defaultWorkdayStartMinutes
        let storedEnd = UserDefaults.standard.object(forKey: "cadence.workday.endMinutes")
        workdayEndMinutes = storedEnd != nil ? UserDefaults.standard.integer(forKey: "cadence.workday.endMinutes") : Constants.Day.defaultWorkdayEndMinutes
        let storedWake = UserDefaults.standard.object(forKey: "cadence.day.wakeMinutes")
        wakeMinutes = storedWake != nil ? UserDefaults.standard.integer(forKey: "cadence.day.wakeMinutes") : Constants.Day.defaultWakeMinutes
        let storedSleep = UserDefaults.standard.object(forKey: "cadence.day.sleepMinutes")
        sleepMinutes = storedSleep != nil ? UserDefaults.standard.integer(forKey: "cadence.day.sleepMinutes") : Constants.Day.defaultSleepMinutes
        setupCallbacks()
        statsStore.pruneShortSessions(maxSeconds: 120, sessionTypeStore: sessionTypeStore)
        idleNudger.attach(to: self)
        idleNudger.start()
    }

    // MARK: - Lifecycle

    func onAppear() {
        statsStore.ensureToday()
        calendarService.refreshNextEvent()
        calendarService.startPeriodicRefresh()

        Task { @MainActor in
            await calendarService.requestAccess()
            await notificationService.requestPermission()
        }
    }

    // MARK: - Session Control

    func startSession() {
        let duration = resolvedDuration()
        guard duration > 0 else { return }

        guard let config = sessionTypeStore.config(for: selectedTypeId) else { return }

        let session = Session(typeId: config.id, mode: config.mode, durationSeconds: duration)
        activeSession = session
        meetingWarningFired = false
        timerEngine.start(duration: duration)

        if config.sitStandEnabled {
            sitStandManager.start()
        }

        if config.musicEnabled {
            MusicLauncher.playPlaylist(config.musicPlaylist)
        }

        applyBlockerForSession(typeId: config.id)

        idleNudger.noteSessionActivity()
        currentScreen = .active

        updateMenuBarTitle()
    }

    private func applyBlockerForSession(typeId: String) {
        if !websiteBlocker.blockedSites.isEmpty && websiteBlocker.shouldBlock(typeId: typeId) {
            websiteBlocker.activate()
        } else {
            websiteBlocker.deactivate()
        }
    }

    func pauseSession() {
        timerEngine.pause()
        sitStandManager.pause()
    }

    func resumeSession() {
        timerEngine.resume()
        if let config = activeSession.flatMap({ sessionTypeStore.config(for: $0.typeId) }), config.sitStandEnabled {
            sitStandManager.resume()
        }
    }

    /// "End Session" — stop the current session and drop back to idle.
    func endSession() {
        if let session = activeSession {
            recordSession(session: session, elapsed: session.elapsed)
        }
        cleanupSession()
    }

    func addFiveMinutes() {
        guard let session = activeSession else { return }
        let newSession = Session(extending: session, additionalSeconds: 5 * 60)
        activeSession = newSession
        timerEngine.start(duration: newSession.remaining)
    }

    /// Switch the active session to a different type without leaving the
    /// active screen. The new session runs for the remaining time of the
    /// current slot.
    func switchSession(to typeId: String) {
        guard let session = activeSession else { return }
        guard let newConfig = sessionTypeStore.config(for: typeId) else { return }
        guard newConfig.id != session.typeId else { return }
        let remaining = session.remaining
        guard remaining > 60 else { return }

        recordSession(session: session, elapsed: session.elapsed)

        _ = sitStandManager.stop()
        timerEngine.stop()
        completedStandingSeconds = 0
        isSessionComplete = false
        isExtending = false
        meetingWarningFired = false

        let newSession = Session(typeId: newConfig.id, mode: newConfig.mode, durationSeconds: remaining)
        activeSession = newSession
        selectedTypeId = newConfig.id

        timerEngine.start(duration: remaining)
        if newConfig.sitStandEnabled { sitStandManager.start() }
        if newConfig.musicEnabled { MusicLauncher.playPlaylist(newConfig.musicPlaylist) }

        updateMenuBarTitle()
    }

    // MARK: - Duration

    func resolvedDuration() -> TimeInterval {
        if isUntilNextEventActive {
            return calendarService.durationUntilNextEvent ?? 0
        }
        if isUntilEndOfEventActive {
            return calendarService.durationUntilEndOfEvent ?? 0
        }
        if isUntilTimeActive {
            let seconds = untilTime.timeIntervalSince(Date())
            return seconds > 0 ? seconds : 0
        }
        if let minutes = durationMinutes {
            return TimeInterval(minutes) * 60
        }
        if let custom = Int(customText), custom > 0 {
            return TimeInterval(custom) * 60
        }
        return 0
    }

    func selectPreset(_ minutes: Int) {
        durationMinutes = minutes
        customText = ""
        isUntilTimeActive = false
        isUntilNextEventActive = false
        isUntilEndOfEventActive = false
    }

    func enterCustom() {
        durationMinutes = nil
        isUntilTimeActive = false
        isUntilNextEventActive = false
        isUntilEndOfEventActive = false
    }

    func enterUntilTime() {
        durationMinutes = nil
        customText = ""
        isUntilTimeActive = true
        isUntilNextEventActive = false
        isUntilEndOfEventActive = false
    }

    var isUntilEndOfEventActive: Bool = false

    func enterUntilNextEvent() {
        durationMinutes = nil
        customText = ""
        isUntilTimeActive = false
        isUntilNextEventActive = true
        isUntilEndOfEventActive = false
    }

    func enterUntilEndOfEvent() {
        durationMinutes = nil
        customText = ""
        isUntilTimeActive = false
        isUntilNextEventActive = false
        isUntilEndOfEventActive = true
    }

    static func nextTopOfHour() -> Date {
        let cal = Calendar.current
        let now = Date()
        guard let next = cal.date(byAdding: .hour, value: 1, to: cal.date(bySetting: .minute, value: 0, of: now) ?? now) else {
            return now.addingTimeInterval(3600)
        }
        // If we're already at :00, jump to the next hour
        return next > now ? next : next.addingTimeInterval(3600)
    }

    // MARK: - Inline Completion

    func showCompletionScreen(session: Session) {
        completedStandingSeconds = sitStandManager.isActive ? sitStandManager.totalStandingSeconds : 0
        sitStandManager.pause()
        timerEngine.stop()
        // Keep activeSession for elapsed/category display. Its `elapsed`
        // keeps climbing (overtime) while the completion screen waits, and is
        // recorded against this session when the user finally moves on.
        menuBarIcon = "clock.fill"
        menuBarTimerText = nil
        isSessionComplete = true
        bringWindowToFront?()
    }

    func dismissCompletion() {
        if let session = activeSession {
            recordSession(session: session, elapsed: session.elapsed)
        }
        _ = sitStandManager.stop()
        isSessionComplete = false
        isExtending = false
        completedStandingSeconds = 0
        activeSession = nil
        calendarService.refreshNextEvent()
        currentScreen = .starting
        websiteBlocker.deactivate()
        menuBarIcon = "clock.fill"
        menuBarTimerText = nil
    }

    func showExtendScreen() {
        isExtending = true
        selectPreset(15)
    }

    func extendSession() {
        guard let session = activeSession else { return }
        let duration = resolvedDuration()
        guard duration > 0 else { return }

        activeSession = Session(extending: session, additionalSeconds: duration)
        meetingWarningFired = false
        timerEngine.start(duration: duration)

        if let config = sessionTypeStore.config(for: session.typeId), config.sitStandEnabled {
            sitStandManager.resume()
        }

        isSessionComplete = false
        isExtending = false
        currentScreen = .active
        updateMenuBarTitle()
    }

    func cancelExtension() {
        dismissCompletion()
    }

    // MARK: - Next-session suggestions

    /// The session type Cadence recommends next: alternate focus and breaks,
    /// slot lunch near midday, and steer within each mode toward the type
    /// furthest from its daily goal — so every goal gets met without the user
    /// planning anything. Shown on the active card ("up next"), the completion
    /// card, and the idle card.
    func suggestedNextSession(at now: Date = Date()) -> SessionSuggestion? {
        statsStore.ensureToday()
        let stats = statsStore.today
        let types = sessionTypeStore.orderedTypes
        func remaining(_ config: SessionTypeConfig) -> Int {
            max(0, config.dailyGoalMinutes - stats.minutes(for: config.id))
        }

        // Keeps a suggested block from overrunning the next calendar event.
        func fitBeforeNextEvent(_ minutes: Int) -> Int {
            guard let seconds = calendarService.durationUntilNextEvent else { return minutes }
            return max(1, min(minutes, Int(seconds / 60)))
        }

        // What to do when the current session ends — or now, when idle. This is
        // the vantage point for the "up next" suggestion, so a meeting the
        // active session already covers is looked past, not re-recommended.
        let reference = activeSession?.targetEndDate ?? now

        // A meeting is in progress at, or starts within a few minutes of, the
        // reference point: recommend a Meeting Focus session running until it
        // ends, rather than a timed block that would overrun it. A meeting the
        // active session already covers ends at ~reference, so it's excluded via
        // `coveredTolerance` — otherwise back-to-back meetings would re-surface
        // the one just finishing instead of the next one.
        let coveredTolerance: TimeInterval = 2 * 60
        let imminentWindow: TimeInterval = 5 * 60
        if let meeting = calendarService.timedEventsToday
            .sorted(by: { $0.startDate < $1.startDate })
            .first(where: { $0.endDate > reference + coveredTolerance
                && $0.startDate.timeIntervalSince(reference) < imminentWindow }),
           let meetingFocus = types.first(where: { $0.id == "meeting_focus" })
               ?? types.first(where: { $0.mode == .focus }) {
            let seconds = meeting.endDate.timeIntervalSince(reference)
            let title = meeting.title
            return SessionSuggestion(
                config: meetingFocus,
                minutes: max(1, Int((seconds / 60).rounded())),
                reason: title.map { "Until “\($0)” ends" } ?? "Until your meeting ends"
            )
        }

        // The session this suggestion follows: the active one, or when idle
        // the most recently finished one today.
        let previousTypeId = activeSession?.typeId
            ?? stats.sessionLog.max(by: { $0.endDate < $1.endDate })?.category
        let afterFocus = previousTypeId.flatMap { sessionTypeStore.config(for: $0)?.mode } == .focus

        // Lunch only close to noon / during the 12–1 window, and only once the
        // day is underway (a session is active or has already ended).
        let calendar = Calendar.current
        let minuteOfDay = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let inLunchWindow = minuteOfDay >= Constants.Suggestions.lunchWindowStartMinutes
            && minuteOfDay < Constants.Suggestions.lunchWindowEndMinutes
        let dayUnderway = activeSession != nil || !stats.sessionLog.isEmpty
        if inLunchWindow, dayUnderway,
           let lunch = types.first(where: { $0.id == "lunch" }), remaining(lunch) > 0 {
            return SessionSuggestion(
                config: lunch,
                minutes: fitBeforeNextEvent(min(remaining(lunch), Constants.Suggestions.lunchDurationMinutes)),
                reason: "It’s lunchtime"
            )
        }

        // After focus: a break, preferring the type furthest from its goal.
        // Sized to chip away at the goal without ballooning the break.
        if afterFocus {
            let breaks = types.filter { $0.mode == .break && $0.id != "lunch" }
            let pick = breaks.filter { remaining($0) > 0 }.max { remaining($0) < remaining($1) }
                ?? breaks.first
            if let pick {
                let minutes = remaining(pick) > 0
                    ? min(max(remaining(pick), 5), 15)
                    : Constants.Suggestions.breakMinutes
                return SessionSuggestion(config: pick, minutes: fitBeforeNextEvent(minutes), reason: breakReason(at: now))
            }
        }

        // Otherwise (fresh day, or coming off a break): focus, preferring the
        // focus type with the most goal time outstanding.
        let focusTypes = types.filter { $0.mode == .focus }
        if let pick = focusTypes.filter({ remaining($0) > 0 }).max(by: { remaining($0) < remaining($1) })
            ?? focusTypes.first {
            let left = remaining(pick)
            let minutes = left > 0
                ? min(max(left, 15), Constants.Suggestions.focusBlockMinutes)
                : Constants.Suggestions.focusBlockMinutes
            let reason: String?
            if pick.dailyGoalMinutes > 0 {
                reason = left > 0
                    ? "\(left)m left to hit today’s \(pick.name.lowercased()) goal"
                    : "\(pick.name) goal met for today"
            } else {
                reason = nil
            }
            return SessionSuggestion(config: pick, minutes: fitBeforeNextEvent(minutes), reason: reason)
        }
        if let any = types.first {
            return SessionSuggestion(config: any, minutes: fitBeforeNextEvent(15), reason: nil)
        }
        return nil
    }

    /// "It’s been 47 min since your last break" — measured from the end of
    /// the last break-mode session today, or from the day's first session
    /// when no break has been taken yet.
    private func breakReason(at now: Date) -> String? {
        guard let minutes = minutesSinceLastBreak(at: now), minutes >= 1 else { return nil }
        let hasBreakToday = statsStore.today.sessionLog.contains {
            sessionTypeStore.config(for: $0.category)?.mode == .break
        }
        return hasBreakToday
            ? "It’s been \(minutes) min since your last break"
            : "No breaks yet today — \(minutes) min and counting"
    }

    func minutesSinceLastBreak(at now: Date = Date()) -> Int? {
        let log = statsStore.today.sessionLog
        if let lastBreakEnd = log
            .filter({ sessionTypeStore.config(for: $0.category)?.mode == .break })
            .map(\.endDate).max() {
            return max(0, Int(now.timeIntervalSince(lastBreakEnd) / 60))
        }
        var starts = log.map(\.startDate)
        if let active = activeSession { starts.append(active.startDate) }
        guard let dayStart = starts.min() else { return nil }
        return max(0, Int(now.timeIntervalSince(dayStart) / 60))
    }

    /// Records the finished (or still-running) session and immediately starts
    /// the suggested next one. Used from the completion card and the active
    /// card's "up next" switch.
    func startSuggestedSession() {
        guard let suggestion = suggestedNextSession() else {
            dismissCompletion()
            return
        }
        if let session = activeSession {
            recordSession(session: session, elapsed: session.elapsed)
        }
        _ = sitStandManager.stop()
        isSessionComplete = false
        isExtending = false
        completedStandingSeconds = 0
        activeSession = nil

        selectedTypeId = suggestion.config.id
        selectPreset(suggestion.minutes)
        startSession()
    }

    // MARK: - Posture

    func acceptPostureSwitch() {
        sitStandManager.toggle()
        currentScreen = .active
    }

    func dismissPosturePrompt() {
        sitStandManager.dismissPrompt()
        currentScreen = .active
    }

    // MARK: - Private

    private func setupCallbacks() {
        timerEngine.onTick = { [weak self] remaining in
            guard let self else { return }
            self.sitStandManager.tick()
            self.updateMenuBarTitle()
            self.checkMeetingWarning()
        }

        timerEngine.onComplete = { [weak self] in
            guard let self, let session = self.activeSession else { return }
            self.notificationService.sendSessionComplete(mode: session.mode)
            self.showCompletionScreen(session: session)
        }

        sitStandManager.onPromptSwitch = { [weak self] suggestedPhase in
            guard let self else { return }
            self.suggestedPosture = suggestedPhase
            self.currentScreen = .posturePrompt
            self.notificationService.sendPostureSwitch(to: suggestedPhase)
            self.bringWindowToFront?()
        }

    }

    func showIdleNudge() {
        // Only surface the nudge screen when no session is in progress.
        guard activeSession == nil else { return }
        currentScreen = .idleNudge
        bringWindowToFront?()
    }

    func dismissIdleNudge() {
        guard currentScreen == .idleNudge else { return }
        currentScreen = .starting
    }

    private func recordSession(session: Session, elapsed: TimeInterval) {
        // Drop trivially short sessions so they don't clutter the day's log.
        guard elapsed > 120 else { return }
        switch session.mode {
        case .focus:
            // The sit/stand timer is shared across focus / meeting-focus sessions,
            // so record only the standing accrued during this session.
            let standingTime = sitStandManager.consumeStandingForRecord()
            statsStore.recordFocusSession(durationSeconds: elapsed, standingSeconds: standingTime, typeId: session.typeId, startDate: session.startDate)
        case .break:
            statsStore.recordBreakSession(durationSeconds: elapsed, typeId: session.typeId, startDate: session.startDate)
        }
    }

    private func cleanupSession() {
        _ = sitStandManager.stop()
        timerEngine.stop()
        activeSession = nil
        isSessionComplete = false
        isExtending = false
        completedStandingSeconds = 0
        currentScreen = .starting
        menuBarIcon = "clock.fill"
        menuBarTimerText = nil
        calendarService.refreshNextEvent()
        websiteBlocker.deactivate()
        idleNudger.noteSessionActivity()
    }

    private func updateMenuBarTitle() {
        guard timerEngine.isRunning else {
            menuBarIcon = "clock.fill"
            menuBarTimerText = nil
            return
        }
        if let session = activeSession {
            menuBarIcon = sessionTypeStore.config(for: session.typeId)?.icon ?? "clock.fill"
        } else {
            menuBarIcon = "clock.fill"
        }
        menuBarTimerText = TimeFormatting.mmss(timerEngine.remaining)
    }

    private func checkMeetingWarning() {
        guard !meetingWarningFired,
              let event = calendarService.nextEvent,
              timerEngine.isRunning
        else { return }

        let secondsUntil = event.startDate.timeIntervalSince(Date())
        if secondsUntil <= Constants.Notification.meetingWarningLeadTime && secondsUntil > 0 {
            meetingWarningFired = true
            notificationService.sendMeetingWarning(
                eventTitle: event.title ?? "Upcoming event",
                minutesAway: max(1, Int(secondsUntil / 60))
            )
        }
    }
}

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

/// How Cadence drives your day.
/// - `manual`: you pick every session yourself.
/// - `hybrid`: you start sessions yourself, but when one ends Cadence suggests
///   the next session type (what auto mode would pick) alongside Extend.
/// - `auto`: Cadence generates and runs your whole day.
enum DayMode: String, Codable, CaseIterable {
    case manual, hybrid, auto

    var label: String {
        switch self {
        case .manual: "Manual"
        case .hybrid: "Hybrid"
        case .auto: "Auto"
        }
    }

    var detail: String {
        switch self {
        case .manual: "You choose every session."
        case .hybrid: "You start sessions; Cadence suggests what’s next when one ends."
        case .auto: "Cadence plans and runs your whole day."
        }
    }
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

    // MARK: - Day mode
    var dayMode: DayMode = .hybrid {
        didSet { UserDefaults.standard.set(dayMode.rawValue, forKey: "cadence.dayMode") }
    }

    /// Full auto: Cadence generates and runs the entire day. Gates the
    /// whole-day generation/scheduling behaviour throughout the app.
    var autoModeEnabled: Bool { dayMode == .auto }
    /// Hybrid: manual starts, but suggest the next session when one ends.
    var isHybridMode: Bool { dayMode == .hybrid }
    var autoModeEndHour: Int = Constants.AutoMode.defaultEndOfDayHour {
        didSet { UserDefaults.standard.set(autoModeEndHour, forKey: "cadence.autoMode.endHour") }
    }
    var autoModeEndMinute: Int = Constants.AutoMode.defaultEndOfDayMinute {
        didSet { UserDefaults.standard.set(autoModeEndMinute, forKey: "cadence.autoMode.endMinute") }
    }
    // MARK: - Work day — the base window the radial clock spans (it stretches
    // to fit any session that starts earlier or runs later).
    var workdayStartMinutes: Int = Constants.Day.defaultWorkdayStartMinutes {
        didSet { UserDefaults.standard.set(workdayStartMinutes, forKey: "cadence.workday.startMinutes") }
    }
    var workdayEndMinutes: Int = Constants.Day.defaultWorkdayEndMinutes {
        didSet { UserDefaults.standard.set(workdayEndMinutes, forKey: "cadence.workday.endMinutes") }
    }

    var daySchedule: DaySchedule?
    var isAutoModeRunning: Bool = false
    /// Set when auto mode is parked on a calendar event between sessions.
    var waitingForEvent: ScheduleEntry?
    /// True when the user has explicitly ended a session and we should show
    /// the manual-pick screen in the middle column instead of the day plan.
    var forceManualScreen: Bool = false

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
        // Day mode: default to hybrid for new installs. Migrate the old
        // auto-mode bool for anyone upgrading (true → auto, false → manual).
        if let raw = UserDefaults.standard.string(forKey: "cadence.dayMode"),
           let mode = DayMode(rawValue: raw) {
            dayMode = mode
        } else if UserDefaults.standard.object(forKey: "cadence.autoMode") != nil {
            dayMode = UserDefaults.standard.bool(forKey: "cadence.autoMode") ? .auto : .manual
        } else {
            dayMode = .hybrid
        }
        let storedHour = UserDefaults.standard.object(forKey: "cadence.autoMode.endHour")
        autoModeEndHour = storedHour != nil ? UserDefaults.standard.integer(forKey: "cadence.autoMode.endHour") : Constants.AutoMode.defaultEndOfDayHour
        let storedMinute = UserDefaults.standard.object(forKey: "cadence.autoMode.endMinute")
        autoModeEndMinute = storedMinute != nil ? UserDefaults.standard.integer(forKey: "cadence.autoMode.endMinute") : Constants.AutoMode.defaultEndOfDayMinute
        let storedStart = UserDefaults.standard.object(forKey: "cadence.workday.startMinutes")
        workdayStartMinutes = storedStart != nil ? UserDefaults.standard.integer(forKey: "cadence.workday.startMinutes") : Constants.Day.defaultWorkdayStartMinutes
        let storedEnd = UserDefaults.standard.object(forKey: "cadence.workday.endMinutes")
        workdayEndMinutes = storedEnd != nil ? UserDefaults.standard.integer(forKey: "cadence.workday.endMinutes") : Constants.Day.defaultWorkdayEndMinutes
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
            // Now that access is resolved, regenerate the day's schedule so
            // calendar events show up on first launch.
            if autoModeEnabled {
                generateDaySchedule()
            }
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
        forceManualScreen = false

        // In auto mode, integrate this manually-started session into the
        // schedule so it shows up alongside the generated entries.
        if autoModeEnabled {
            integrateManualSessionIntoSchedule(session: session, config: config)
        }

        updateMenuBarTitle()
    }

    private func applyBlockerForSession(typeId: String) {
        if !websiteBlocker.blockedSites.isEmpty && websiteBlocker.shouldBlock(typeId: typeId) {
            websiteBlocker.activate()
        } else {
            websiteBlocker.deactivate()
        }
    }

    private func integrateManualSessionIntoSchedule(session: Session, config: SessionTypeConfig) {
        var schedule = daySchedule ?? DaySchedule(entries: [], generatedAt: Date(), dayDate: DailyStats.todayKey())

        let newEntry = ScheduleEntry(
            id: UUID(),
            typeId: config.id,
            startTime: session.startDate,
            endTime: session.targetEndDate,
            source: .generated
        )

        // Find last past index BEFORE inserting.
        let now = Date()
        var lastPast = -1
        for (i, entry) in schedule.entries.enumerated() {
            if entry.endTime <= now {
                lastPast = i
            } else {
                break
            }
        }
        schedule.entries.insert(newEntry, at: lastPast + 1)
        schedule.repackFillingGaps(pinnedID: newEntry.id, lockedThroughIndex: lastPast, endOfDay: autoModeEndOfDay)
        if let newIdx = schedule.entries.firstIndex(where: { $0.id == newEntry.id }) {
            schedule.currentIndex = newIdx
        }
        isAutoModeRunning = true
        waitingForEvent = nil
        daySchedule = schedule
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

    func endSessionEarly() {
        guard let session = activeSession else { return }
        let elapsed = session.elapsed
        recordSession(session: session, elapsed: elapsed)
        cleanupSession()

        if isAutoModeRunning {
            daySchedule?.advanceToNext()
            startNextScheduledSession()
        }
    }

    /// "End Session" — stop the current session, drop the user back on the
    /// manual session-picker screen. Auto mode stays enabled but the middle
    /// column shows manual controls until the user starts something.
    func endSession() {
        if let session = activeSession {
            recordSession(session: session, elapsed: session.elapsed)
        }
        // If a calendar event is the current "active" thing, treat it as
        // completed.
        completeCurrentCalendarEventIfAny()
        cleanupSession()
        // Advance the schedule cursor past the just-ended entry so the next
        // "Start next session" picks up the following one.
        if let schedule = daySchedule, schedule.currentIndex < schedule.entries.count {
            daySchedule?.advanceToNext()
        }
        forceManualScreen = true
        currentScreen = .starting
    }

    /// "Start next session" — start the entry the schedule is parked on. If
    /// past entries are stale, skip over them first.
    func startUpcomingSession() {
        guard var schedule = daySchedule else { return }
        let now = Date()
        while schedule.currentIndex < schedule.entries.count
            && schedule.entries[schedule.currentIndex].endTime <= now {
            schedule.currentIndex += 1
        }
        daySchedule = schedule
        if !isAutoModeRunning {
            isAutoModeRunning = true
        }
        startNextScheduledSession()
    }

    /// True when there's still something upcoming in the schedule to start.
    var hasUpcomingSession: Bool {
        guard let schedule = daySchedule else { return false }
        let now = Date()
        return schedule.entries.contains { $0.endTime > now }
    }

    /// "End Day" — terminate the rest of the day's schedule and silence the
    /// idle nudge until tomorrow. Records the active session if any.
    func endDay() {
        if let session = activeSession {
            recordSession(session: session, elapsed: session.elapsed)
        }
        completeCurrentCalendarEventIfAny()
        _ = sitStandManager.stop()
        timerEngine.stop()
        activeSession = nil
        isSessionComplete = false
        isExtending = false
        completedStandingSeconds = 0
        websiteBlocker.deactivate()
        isAutoModeRunning = false
        daySchedule = nil
        waitingForEvent = nil
        forceManualScreen = false
        currentScreen = .starting
        menuBarIcon = "clock.fill"
        menuBarTimerText = nil
        idleNudger.suppressUntilTomorrow()
    }

    /// "Take a Break" — end the current session and start a 10-minute break.
    /// Behaves like any other session (can be extended, ended, etc.).
    func takeBreak() {
        if let session = activeSession {
            recordSession(session: session, elapsed: session.elapsed)
        }
        completeCurrentCalendarEventIfAny()
        _ = sitStandManager.stop()
        timerEngine.stop()
        websiteBlocker.deactivate()

        let breakConfig = sessionTypeStore.config(for: "break") ?? sessionTypeStore.orderedTypes.first(where: { $0.mode == .break })
        guard let config = breakConfig else { return }

        let duration: TimeInterval = 10 * 60
        let breakSession = Session(typeId: config.id, mode: .break, durationSeconds: duration)
        activeSession = breakSession
        selectedTypeId = config.id
        meetingWarningFired = false
        isSessionComplete = false
        isExtending = false
        completedStandingSeconds = 0

        timerEngine.start(duration: duration)
        idleNudger.noteSessionActivity()

        currentScreen = .active
        forceManualScreen = false

        if autoModeEnabled {
            integrateManualSessionIntoSchedule(session: breakSession, config: config)
        }

        updateMenuBarTitle()
    }

    /// If a calendar event was the "current" thing being waited on, mark it
    /// as complete by truncating its end time to now and clearing the wait.
    private func completeCurrentCalendarEventIfAny() {
        guard waitingForEvent != nil else { return }
        if var schedule = daySchedule,
           schedule.currentIndex > 0,
           schedule.currentIndex - 1 < schedule.entries.count {
            let idx = schedule.currentIndex - 1
            if schedule.entries[idx].source == .calendarEvent {
                schedule.entries[idx].endTime = Date()
                daySchedule = schedule
            }
        }
        waitingForEvent = nil
    }

    func addFiveMinutes() {
        guard let session = activeSession else { return }
        let newSession = Session(extending: session, additionalSeconds: 5 * 60)
        activeSession = newSession
        timerEngine.start(duration: newSession.remaining)
    }

    /// Switch the active session to a different type without leaving the
    /// active screen. The new session runs for the remaining time of the
    /// current slot; in auto mode the rest of the day's schedule is
    /// regenerated so it reflects the updated stats.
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

        if isAutoModeRunning {
            regenerateScheduleAfterCurrentSession()
        }

        updateMenuBarTitle()
    }

    // MARK: - Schedule editing

    /// User-driven edit to a scheduled entry. Pins the entry at the new
    /// time/type and reflows the other generated entries into the gaps.
    func updateScheduleEntry(id: UUID, typeId: String, start: Date, end: Date) {
        guard var schedule = daySchedule else { return }
        let locked = lockedThroughIndex(in: schedule)
        schedule.applyEdit(id: id, typeId: typeId, start: start, end: end, lockedThroughIndex: locked, endOfDay: autoModeEndOfDay)
        daySchedule = schedule
    }

    /// User signaling a calendar event has started (possibly early). Moves
    /// the event's startTime to now (keeping the original end time), ends any
    /// active session, and enters the meeting as the active session.
    func startCalendarEventEarly(_ id: UUID) {
        guard var schedule = daySchedule,
              let idx = schedule.entries.firstIndex(where: { $0.id == id }),
              schedule.entries[idx].source == .calendarEvent else { return }
        let now = Date()
        guard schedule.entries[idx].endTime > now else { return }

        if let active = activeSession {
            recordSession(session: active, elapsed: active.elapsed)
            _ = sitStandManager.stop()
            timerEngine.stop()
            activeSession = nil
            isSessionComplete = false
            isExtending = false
            completedStandingSeconds = 0
            meetingWarningFired = false
            websiteBlocker.deactivate()
            idleNudger.noteSessionActivity()
        }

        schedule.entries[idx].startTime = now
        let locked = lockedThroughIndex(in: schedule)
        schedule.repackFillingGaps(pinnedID: id, lockedThroughIndex: locked, endOfDay: autoModeEndOfDay)
        if let newEventIdx = schedule.entries.firstIndex(where: { $0.id == id }) {
            schedule.currentIndex = newEventIdx
        }
        daySchedule = schedule

        if let event = daySchedule?.entries.first(where: { $0.id == id }) {
            enterMeetingSession(event)
        }
    }

    /// Treat the calendar event as the active session. Counts down to the
    /// event's end and auto-advances when finished. Sit/stand tracking and
    /// website blocking run alongside, matching focus session behavior.
    private func enterMeetingSession(_ entry: ScheduleEntry) {
        let duration = max(1, entry.endTime.timeIntervalSince(Date()))
        let session = Session(typeId: "meeting", mode: .focus, durationSeconds: duration)
        activeSession = session
        waitingForEvent = entry
        meetingWarningFired = false
        isSessionComplete = false
        isExtending = false
        completedStandingSeconds = 0
        timerEngine.start(duration: duration)
        sitStandManager.start()
        applyBlockerForSession(typeId: "meeting")
        idleNudger.noteSessionActivity()
        currentScreen = .active
        forceManualScreen = false
        updateMenuBarTitle()
    }

    /// Drag-and-drop reorder. `beforeID` is the entry the source is being
    /// inserted in front of; pass nil to append at the end. Past/running
    /// entries are locked.
    func reorderScheduleEntry(_ sourceID: UUID, beforeID: UUID?) {
        guard var schedule = daySchedule else { return }
        let locked = lockedThroughIndex(in: schedule)
        schedule.reorderEntry(id: sourceID, beforeID: beforeID, lockedThroughIndex: locked, endOfDay: autoModeEndOfDay)
        daySchedule = schedule
    }

    /// The last index whose entry should not be moved by a repack: the
    /// currently active entry, or otherwise the latest entry whose end has
    /// already passed.
    private func lockedThroughIndex(in schedule: DaySchedule) -> Int {
        if activeSession != nil {
            return schedule.currentIndex
        }
        let now = Date()
        var last = -1
        for (i, entry) in schedule.entries.enumerated() {
            if entry.endTime <= now {
                last = i
            } else {
                break
            }
        }
        return last
    }

    /// Start a specific scheduled entry now. If a session is running, it's
    /// recorded and ended. The entry preserves its planned duration, and the
    /// rest of the day repacks behind it.
    func startScheduledEntry(_ id: UUID) {
        guard isAutoModeRunning, let schedule = daySchedule else { return }
        guard let entryIdx = schedule.entries.firstIndex(where: { $0.id == id }) else { return }
        let entry = schedule.entries[entryIdx]
        guard entry.source == .generated else { return }
        guard let config = sessionTypeStore.config(for: entry.typeId) else { return }

        // End any running session first.
        if let active = activeSession {
            recordSession(session: active, elapsed: active.elapsed)
            _ = sitStandManager.stop()
            timerEngine.stop()
            activeSession = nil
            isSessionComplete = false
            isExtending = false
            completedStandingSeconds = 0
            meetingWarningFired = false
        }

        // Reposition the entry to start now, then repack.
        let duration = entry.durationSeconds
        let now = Date()
        var working = schedule
        working.entries[entryIdx].startTime = now
        working.entries[entryIdx].endTime = now.addingTimeInterval(duration)
        working.repackGenerated(after: entryIdx, endOfDay: autoModeEndOfDay)
        // currentIndex points at the new active entry. Walk past anything
        // earlier in the new sorted order.
        if let newIdx = working.entries.firstIndex(where: { $0.id == id }) {
            working.currentIndex = newIdx
        }
        daySchedule = working

        // Start the session.
        let session = Session(typeId: config.id, mode: config.mode, durationSeconds: duration)
        activeSession = session
        selectedTypeId = config.id
        timerEngine.start(duration: duration)
        if config.sitStandEnabled { sitStandManager.start() }
        if config.musicEnabled { MusicLauncher.playPlaylist(config.musicPlaylist) }
        applyBlockerForSession(typeId: config.id)
        idleNudger.noteSessionActivity()
        waitingForEvent = nil
        forceManualScreen = false
        currentScreen = .active
        updateMenuBarTitle()
    }

    /// Change the end time of the currently active session (and the corresponding
    /// schedule entry), then auto-shift the remaining day.
    func setActiveSessionEnd(_ newEnd: Date) {
        guard let session = activeSession else { return }
        let minEnd = Date().addingTimeInterval(60)
        let clamped = max(newEnd, minEnd)
        let updated = Session(retiming: session, newEnd: clamped)
        activeSession = updated
        timerEngine.start(duration: updated.remaining)

        // Reflect in schedule and reflow remaining entries into the gaps.
        if isAutoModeRunning, var schedule = daySchedule {
            let idx = schedule.currentIndex
            if idx < schedule.entries.count, schedule.entries[idx].source == .generated {
                let activeID = schedule.entries[idx].id
                schedule.entries[idx].endTime = clamped
                schedule.repackFillingGaps(pinnedID: activeID, lockedThroughIndex: idx, endOfDay: autoModeEndOfDay)
                if let newIdx = schedule.entries.firstIndex(where: { $0.id == activeID }) {
                    schedule.currentIndex = newIdx
                }
                daySchedule = schedule
            }
        }
        updateMenuBarTitle()
    }

    private var autoModeEndOfDay: Date {
        let cal = Calendar.current
        return cal.date(bySettingHour: autoModeEndHour, minute: autoModeEndMinute, second: 0, of: Date()) ?? Date().addingTimeInterval(24 * 3600)
    }

    private func regenerateScheduleAfterCurrentSession() {
        guard let session = activeSession else { return }
        let events = calendarService.fetchAllEventsToday()
        let resumeAt = Date().addingTimeInterval(session.remaining)
        daySchedule = ScheduleGenerator.generate(
            calendarEvents: events,
            sessionTypes: sessionTypeStore.orderedTypes,
            stats: statsStore.today,
            startTime: resumeAt,
            endOfDayHour: autoModeEndHour,
            endOfDayMinute: autoModeEndMinute
        )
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

    /// Like `dismissCompletion`, but instead of auto-advancing the schedule
    /// it drops the user on the manual session-picker.
    func dismissCompletionToManual() {
        if let session = activeSession {
            recordSession(session: session, elapsed: session.elapsed)
        }
        _ = sitStandManager.stop()
        isSessionComplete = false
        isExtending = false
        completedStandingSeconds = 0
        activeSession = nil
        websiteBlocker.deactivate()
        calendarService.refreshNextEvent()
        if let schedule = daySchedule, schedule.currentIndex < schedule.entries.count {
            daySchedule?.advanceToNext()
        }
        forceManualScreen = true
        currentScreen = .starting
        menuBarIcon = "clock.fill"
        menuBarTimerText = nil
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

        if isAutoModeRunning {
            daySchedule?.advanceToNext()
            startNextScheduledSession()
        } else {
            currentScreen = .starting
            websiteBlocker.deactivate()
        }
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

    // MARK: - Hybrid mode suggestions

    /// The session type Cadence recommends starting next — the same intent auto
    /// mode uses: alternate focus and breaks, slot lunch around midday, and only
    /// suggest types that still have daily-goal time remaining. Used by hybrid
    /// mode to prompt the next session when one finishes (and on the idle card).
    func suggestedNextSession() -> (config: SessionTypeConfig, minutes: Int)? {
        statsStore.ensureToday()
        let stats = statsStore.today
        let types = sessionTypeStore.orderedTypes
        func remaining(_ config: SessionTypeConfig) -> Int {
            max(0, config.dailyGoalMinutes - stats.minutes(for: config.id))
        }

        let lastConfig = activeSession.flatMap { sessionTypeStore.config(for: $0.typeId) }
        let lastWasFocus = lastConfig?.mode == .focus

        // Lunch around midday, once we've just wrapped a focus block.
        let hour = Calendar.current.component(.hour, from: Date())
        if lastWasFocus, hour >= 11, hour < 14,
           let lunch = types.first(where: { $0.id == "lunch" }), remaining(lunch) > 0 {
            return (lunch, min(remaining(lunch), Constants.AutoMode.lunchDurationMinutes))
        }

        // After focus, suggest a break — preferring the type with the most
        // daily goal still outstanding so the day stays balanced.
        if lastWasFocus {
            let breaks = types.filter { $0.mode == .break && $0.id != "lunch" }
            let pick = breaks.filter { remaining($0) > 0 }.max { remaining($0) < remaining($1) }
                ?? breaks.first
            if let pick { return (pick, 10) }
        }

        // Otherwise (idle, or coming off a break) suggest focus.
        if let focus = types.first(where: { $0.mode == .focus }) {
            return (focus, Constants.AutoMode.focusBlockMinutes)
        }
        if let any = types.first { return (any, 15) }
        return nil
    }

    /// Records the finished session and immediately starts the suggested next
    /// one. Falls back to the manual picker if there's nothing to suggest.
    func startSuggestedSession() {
        guard let suggestion = suggestedNextSession() else {
            dismissCompletionToManual()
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

    // MARK: - Auto Mode

    func generateDaySchedule() {
        let events = calendarService.fetchAllEventsToday()
        statsStore.ensureToday()
        daySchedule = ScheduleGenerator.generate(
            calendarEvents: events,
            sessionTypes: sessionTypeStore.orderedTypes,
            stats: statsStore.today,
            startTime: Date(),
            endOfDayHour: autoModeEndHour,
            endOfDayMinute: autoModeEndMinute
        )
    }

    /// Switches day mode and applies the associated behaviour: entering auto
    /// builds today's schedule; leaving auto stops any running auto day.
    func setDayMode(_ mode: DayMode) {
        guard mode != dayMode else { return }
        let wasAuto = autoModeEnabled
        dayMode = mode
        if mode == .auto {
            generateDaySchedule()
        } else if wasAuto && isAutoModeRunning {
            stopAutoMode()
        }
    }

    func startDay() {
        guard let schedule = daySchedule, !schedule.entries.isEmpty else { return }
        isAutoModeRunning = true
        startNextScheduledSession()
    }

    func startNextScheduledSession() {
        guard isAutoModeRunning, let schedule = daySchedule else {
            stopAutoMode()
            return
        }

        guard let next = schedule.nextEntry else {
            stopAutoMode()
            return
        }

        if next.source == .calendarEvent {
            enterMeetingSession(next)
            return
        }

        waitingForEvent = nil

        let duration = next.durationSeconds
        guard duration > 0, let config = sessionTypeStore.config(for: next.typeId) else {
            daySchedule?.advanceToNext()
            startNextScheduledSession()
            return
        }

        selectedTypeId = config.id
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

        forceManualScreen = false
        currentScreen = .active
        updateMenuBarTitle()
    }

    func stopAutoMode() {
        isAutoModeRunning = false
        daySchedule = nil
        waitingForEvent = nil
        currentScreen = .starting
        websiteBlocker.deactivate()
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
            // Meetings just end and roll into the next scheduled session —
            // no completion screen. Stats are recorded the same way as a
            // focus session.
            if session.typeId == "meeting" {
                self.recordSession(session: session, elapsed: session.elapsed)
                _ = self.sitStandManager.stop()
                self.activeSession = nil
                self.waitingForEvent = nil
                self.timerEngine.stop()
                self.completedStandingSeconds = 0
                self.websiteBlocker.deactivate()
                if self.isAutoModeRunning {
                    self.daySchedule?.advanceToNext()
                    self.startNextScheduledSession()
                } else {
                    self.currentScreen = .starting
                }
                self.menuBarIcon = "clock.fill"
                self.menuBarTimerText = nil
                return
            }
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

        calendarService.onTodayEventsChanged = { [weak self] in
            self?.recalibrateAutoScheduleForCalendarChange()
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

    private func recalibrateAutoScheduleForCalendarChange() {
        guard isAutoModeRunning else { return }
        if activeSession != nil {
            regenerateScheduleAfterCurrentSession()
        } else {
            generateDaySchedule()
            // If we were parked waiting for an event, restart the queue against
            // the fresh schedule.
            if waitingForEvent != nil {
                waitingForEvent = nil
                startNextScheduledSession()
            }
        }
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
        if !isAutoModeRunning {
            currentScreen = .starting
        }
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

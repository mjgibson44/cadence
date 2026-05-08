import SwiftUI

enum Screen {
    case starting
    case active
    case posturePrompt
    case settings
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
    private let notificationService = NotificationService.shared

    // MARK: - Auto Mode
    var autoModeEnabled: Bool = false {
        didSet { UserDefaults.standard.set(autoModeEnabled, forKey: "cadence.autoMode") }
    }
    var autoModeEndHour: Int = Constants.AutoMode.defaultEndOfDayHour {
        didSet { UserDefaults.standard.set(autoModeEndHour, forKey: "cadence.autoMode.endHour") }
    }
    var autoModeEndMinute: Int = Constants.AutoMode.defaultEndOfDayMinute {
        didSet { UserDefaults.standard.set(autoModeEndMinute, forKey: "cadence.autoMode.endMinute") }
    }
    var daySchedule: DaySchedule?
    var isAutoModeRunning: Bool = false

    // MARK: - Appearance
    var appearanceMode: AppearanceMode = .light {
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
        autoModeEnabled = UserDefaults.standard.bool(forKey: "cadence.autoMode")
        let storedHour = UserDefaults.standard.object(forKey: "cadence.autoMode.endHour")
        autoModeEndHour = storedHour != nil ? UserDefaults.standard.integer(forKey: "cadence.autoMode.endHour") : Constants.AutoMode.defaultEndOfDayHour
        let storedMinute = UserDefaults.standard.object(forKey: "cadence.autoMode.endMinute")
        autoModeEndMinute = storedMinute != nil ? UserDefaults.standard.integer(forKey: "cadence.autoMode.endMinute") : Constants.AutoMode.defaultEndOfDayMinute
        setupCallbacks()
    }

    // MARK: - Lifecycle

    func onAppear() {
        statsStore.ensureToday()
        calendarService.refreshNextEvent()
        calendarService.startPeriodicRefresh()

        Task {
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

        currentScreen = .active
        updateMenuBarTitle()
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

    func addFiveMinutes() {
        guard let session = activeSession else { return }
        let newSession = Session(extending: session, additionalSeconds: 5 * 60)
        activeSession = newSession
        timerEngine.start(duration: newSession.remaining)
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
        // Keep activeSession for elapsed/category display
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

        if isAutoModeRunning {
            daySchedule?.advanceToNext()
            startNextScheduledSession()
        } else {
            currentScreen = .starting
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
            daySchedule?.advanceToNext()
            let delay = max(1, next.endTime.timeIntervalSince(Date()))
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.startNextScheduledSession()
            }
            currentScreen = .starting
            return
        }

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

        currentScreen = .active
        updateMenuBarTitle()
    }

    func stopAutoMode() {
        isAutoModeRunning = false
        daySchedule = nil
        currentScreen = .starting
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

    private func recordSession(session: Session, elapsed: TimeInterval) {
        let standingTime = sitStandManager.totalStandingSeconds > 0 ? sitStandManager.totalStandingSeconds : completedStandingSeconds
        switch session.mode {
        case .focus:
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

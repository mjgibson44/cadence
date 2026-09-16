import SwiftUI

/// The top-level views: the day being lived, then the same days summed a
/// week, a month and a year at a time. The habit grid is still here but no
/// longer offered a tab — everything it showed is on the period pages now.
enum AppMode: String, CaseIterable, Identifiable {
    case day, week, month, year, habit

    /// The modes the header offers, in order.
    static let tabs: [AppMode] = [.day, .week, .month, .year]

    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

/// The full-screen panel currently open, if any.
enum ActivePanel {
    case newSession
    case habitEntry
    case sleepEntry
    case settings
    /// The running session blown up to a full page.
    case activeSession
    /// The search over every day's entries.
    case search
}

/// A session being reflected on after completion or reopened from a summary.
/// Carries its own copy of the details so the prompt still reads correctly
/// after the active session itself has been cleared.
struct PendingReflection: Identifiable {
    enum Source {
        case completedSession
        case summaryEdit
        /// A standalone entry being written now; no logged entry exists yet,
        /// so saving creates one rather than attaching to it.
        case newEntry
    }

    /// Which form to put up. A meal asks about ingredients and how it sat; a
    /// regular entry asks the session questions. What was written is stored
    /// the same way either way — as a reflection on an entry.
    enum Kind {
        case regular
        case food
    }

    let entryId: UUID
    let typeId: String
    let startDate: Date
    let endDate: Date
    let initialReflection: SessionReflection?
    let source: Source
    /// True when there is no session behind this, either because it's being
    /// written now or because it was written that way earlier.
    let isNote: Bool
    let kind: Kind

    init(entryId: UUID, typeId: String, startDate: Date, endDate: Date,
         initialReflection: SessionReflection?, source: Source, isNote: Bool = false,
         kind: Kind = .regular) {
        self.entryId = entryId
        self.typeId = typeId
        self.startDate = startDate
        self.endDate = endDate
        self.initialReflection = initialReflection
        self.source = source
        self.isNote = isNote
        self.kind = kind
    }

    var id: UUID { entryId }
    var durationSeconds: TimeInterval { endDate.timeIntervalSince(startDate) }
    var isEditingSummary: Bool { source == .summaryEdit }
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
    var mode: AppMode = .day
    var activePanel: ActivePanel?

    /// The day the Day page is showing, the Monday of the week the Week page
    /// is showing, and the first of the month the Month page is showing. Each
    /// page shows one at a time and steps through them from its header bar.
    /// None can be set past the present: the pages show what happened, and
    /// today is the end of it. Not persisted — where you had paged to is a
    /// property of this sitting with the app, not of the data.
    private(set) var selectedDay: Date = Calendar.current.startOfDay(for: Date())
    private(set) var selectedWeekStart: Date = WeekRows.start(ofWeekContaining: Date())
    private(set) var selectedMonthStart: Date = MonthRows.start(ofMonthContaining: Date())
    private(set) var selectedYearStart: Date = YearRows.start(ofYearContaining: Date())

    var isSelectedDayToday: Bool {
        selectedDay == Calendar.current.startOfDay(for: Date())
    }

    var isSelectedWeekCurrent: Bool {
        selectedWeekStart == WeekRows.start(ofWeekContaining: Date())
    }

    var isSelectedMonthCurrent: Bool {
        selectedMonthStart == MonthRows.start(ofMonthContaining: Date())
    }

    var isSelectedYearCurrent: Bool {
        selectedYearStart == YearRows.start(ofYearContaining: Date())
    }

    func selectDay(_ date: Date) {
        let calendar = Calendar.current
        selectedDay = min(calendar.startOfDay(for: date), calendar.startOfDay(for: Date()))
    }

    func stepDay(by days: Int) {
        guard let stepped = Calendar.current.date(byAdding: .day, value: days, to: selectedDay)
        else { return }
        selectDay(stepped)
    }

    func selectWeek(containing date: Date) {
        selectedWeekStart = min(WeekRows.start(ofWeekContaining: date),
                                WeekRows.start(ofWeekContaining: Date()))
    }

    func stepWeek(by weeks: Int) {
        guard let stepped = Calendar.current.date(byAdding: .day, value: 7 * weeks,
                                                  to: selectedWeekStart) else { return }
        selectWeek(containing: stepped)
    }

    func selectMonth(containing date: Date) {
        selectedMonthStart = min(MonthRows.start(ofMonthContaining: date),
                                 MonthRows.start(ofMonthContaining: Date()))
    }

    func stepMonth(by months: Int) {
        guard let stepped = Calendar.current.date(byAdding: .month, value: months,
                                                  to: selectedMonthStart) else { return }
        selectMonth(containing: stepped)
    }

    func selectYear(containing date: Date) {
        selectedYearStart = min(YearRows.start(ofYearContaining: date),
                                YearRows.start(ofYearContaining: Date()))
    }

    func stepYear(by years: Int) {
        guard let stepped = Calendar.current.date(byAdding: .year, value: years,
                                                  to: selectedYearStart) else { return }
        selectYear(containing: stepped)
    }

    /// Jumps to one day on the Day page from wherever the app was — a search
    /// hit tapped, say. Closes whatever panel was open, since the day is
    /// what was asked for.
    func showDay(_ date: Date) {
        activePanel = nil
        mode = .day
        selectDay(date)
    }

    /// dayKey → that day's stats, for the pages that read a stretch of days at
    /// once.
    var statsByDay: [String: DailyStats] {
        Dictionary(uniqueKeysWithValues: statsStore.allDays.map { ($0.date, $0) })
    }

    // MARK: - Session setup state (New Session panel)
    var selectedTypeId: String = "focus"
    var durationMinutes: Int? = 45
    /// The "until…" target. Only its hour and minute are the user's — the
    /// picker shows nothing else — so the day it carries is never something
    /// they can see or correct, and it goes stale the moment the app runs
    /// past it. Read it through `nextOccurrence(of:)`, never as an instant.
    var untilTime: Date = AppState.nextTopOfHour()
    var isUntilTimeActive: Bool = false
    var isUntilNextEventActive: Bool = false
    var isUntilEndOfEventActive: Bool = false

    // MARK: - Active session
    private(set) var activeSession: Session?
    /// Set once the planned duration elapses; the session keeps running (and
    /// recording) until the user ends it or starts the next one.
    private(set) var isInOvertime: Bool = false

    // MARK: - Post-session reflection (full-screen prompt)
    /// The session waiting to be reflected on. Non-nil puts the prompt up.
    var pendingReflection: PendingReflection?

    // MARK: - Posture prompt (inline banner in the Day bottom bar)
    var posturePrompt: PosturePhase?

    // MARK: - Idle nudge (inline banner in the Day bottom bar)
    private(set) var isIdleNudgeVisible = false
    /// macOS only — iOS has no system-wide idle signal to nudge from. Lives in
    /// `preferences`; kept here as a pass-through so the switch can also clear
    /// a reminder that is already on screen.
    var idleNudgesEnabled: Bool {
        get { preferences.idleNudgesEnabled }
        set {
            preferences.idleNudgesEnabled = newValue
            if !newValue { isIdleNudgeVisible = false }
        }
    }

    // MARK: - Onboarding
    /// The first-run flow, up until it is finished or skipped.
    var isOnboarding: Bool { !preferences.hasCompletedOnboarding }

    // MARK: - Services
    let preferences: PreferencesStore
    let timerEngine = TimerEngine()
    let sitStandManager = SitStandManager()
    let calendarService = CalendarService()
    let statsStore: StatsStore
    let sessionTypeStore: SessionTypeStore
    let websiteBlocker = WebsiteBlocker()
    let habitStore: HabitStore
    let sleepStore: SleepStore
    let idleNudger = IdleNudger()
    let syncService: SyncService
    private let notificationService = NotificationService.shared

    // MARK: - Menu bar
    var menuBarIcon: String = "clock.fill"
    var menuBarTimerText: String? = nil

    // MARK: - Window management
    var bringWindowToFront: (() -> Void)?

    // MARK: - Active-session persistence
    private static let activeSessionKey = "cadence.activeSession"
    /// Where the sit/stand clock is kept between launches. Saved locally as
    /// well as synced: without it, quitting the app — or iOS suspending it —
    /// restarted the posture phase from zero even though the session resumed
    /// correctly.
    static let postureKey = "cadence.posture"
    /// How long past its target a restored session is still treated as live.
    /// Beyond this the machine was probably asleep, so it's recorded as having
    /// ended at its target rather than resumed with hours of phantom overtime.
    private static let restoreGrace: TimeInterval = 60 * 60

    // MARK: - Meeting warning
    private var meetingWarningFired = false
    /// Keeps sit/stand ticking and the menu bar fresh once the countdown
    /// engine has completed but the session is still running in overtime.
    private var overtimeTimer: Timer?

    init(
        statsStore: StatsStore = StatsStore(),
        habitStore: HabitStore = HabitStore(),
        sleepStore: SleepStore = SleepStore(),
        sessionTypeStore: SessionTypeStore = SessionTypeStore(),
        preferences: PreferencesStore = PreferencesStore(),
        syncService: SyncService? = nil
    ) {
        self.preferences = preferences
        self.statsStore = statsStore
        self.habitStore = habitStore
        self.sleepStore = sleepStore
        self.sessionTypeStore = sessionTypeStore
        self.syncService = syncService ?? SyncService.makeDefault()
        self.syncService.attach(habitStore: habitStore, sleepStore: sleepStore,
                                statsStore: statsStore, sessionTypeStore: sessionTypeStore)
        self.syncService.onRemoteLiveSession = { [weak self] session in
            self?.adoptRemoteSession(session)
        }
        self.syncService.onRemotePosture = { [weak self] state in
            self?.adoptRemotePosture(state)
        }
        setupCallbacks()
        observeStoresForWidgets()
        // Anything ticked in a widget since this process last ran, before the
        // first publish — so the snapshot that goes out is already the truth
        // and the overlay clears in the same beat.
        drainWidgetCommands()
        WidgetCommandQueue.observe { [weak self] in self?.drainWidgetCommands() }
        statsStore.pruneShortSessions(maxSeconds: 120, sessionTypeStore: sessionTypeStore)
        // Before the session: restoring one starts the clock, which then picks
        // up where this left it rather than at the top of a fresh phase.
        restorePosture()
        restoreActiveSession()
        idleNudger.attach(to: self)
        idleNudger.start()
        adoptOnboardingStateForExistingInstalls()
        // After restorePosture: a clock adopted from another device brings its
        // own ratio, and this device's setting is what should win between
        // sessions. Re-applied on every later change through the callback.
        sitStandManager.setLimits(preferences.postureLimits)
        preferences.onChange = { [weak self] in
            guard let self else { return }
            self.sitStandManager.setLimits(self.preferences.postureLimits)
        }
    }

    // MARK: - Widgets

    /// `SyncService.attach` claims every store's single `onChange` slot, so
    /// rather than widen the hook into a list — four stores, one more
    /// observer — the existing closure is wrapped. A local edit still
    /// publishes itself to iCloud exactly as before, and now refreshes the
    /// widgets on the way past.
    private func observeStoresForWidgets() {
        let chain = { [weak self] (existing: (() -> Void)?) -> () -> Void in
            { existing?(); self?.publishWidgetSnapshot() }
        }
        statsStore.onChange = chain(statsStore.onChange)
        habitStore.onChange = chain(habitStore.onChange)
        sleepStore.onChange = chain(sleepStore.onChange)
        sessionTypeStore.onChange = chain(sessionTypeStore.onChange)
    }

    /// Applies whatever was ticked in a widget while the app wasn't looking.
    ///
    /// `setCompleted` stamps the record with `Date()` rather than with when
    /// the tap happened. That is a few minutes' drift at worst and it is the
    /// safe direction: a tick absorbed late still outranks anything older on
    /// another device, which is the only thing the stamp decides.
    private func drainWidgetCommands() {
        let commands = WidgetCommandQueue.drain()
        guard !commands.isEmpty else { return }
        for command in commands {
            habitStore.setCompleted(command.completed, habitId: command.habitId,
                                    on: command.dateKey)
        }
        // setCompleted already fires onChange, which publishes — but that is
        // debounced, and a drain on launch should reach disk before anything
        // else can go wrong.
        publishWidgetSnapshot(immediately: true)
    }

    /// Rebuilds the widgets' read model from the stores as they stand.
    /// Cheap enough to call on every edit — `WidgetBridge` coalesces the
    /// writes — and correct by construction, since it derives rather than
    /// accumulates.
    func publishWidgetSnapshot(immediately: Bool = false) {
        let snapshot = WidgetBridge.snapshot(
            statsStore: statsStore, habitStore: habitStore, sleepStore: sleepStore,
            sessionTypeStore: sessionTypeStore,
            active: activeSession, suggestion: suggestedNextSession()
        )
        if immediately {
            WidgetBridge.publishNow(snapshot)
        } else {
            WidgetBridge.publish(snapshot)
        }
    }

    // MARK: - Active-session persistence

    /// Saves just enough to rebuild the running session after a quit, crash or
    /// reboot: absolute start and target dates, so remaining time is recomputed
    /// rather than counted down from a stale number.
    private func persistActiveSession() {
        // Every start, end, extend, switch and remote adoption comes through
        // here, so this is the one place the widgets' copy of the running
        // session has to be refreshed from.
        defer { publishWidgetSnapshot() }
        defer { syncService.pushLiveSession(activeSession) }
        guard let activeSession, let data = try? JSONEncoder().encode(activeSession) else {
            UserDefaults.standard.removeObject(forKey: Self.activeSessionKey)
            return
        }
        UserDefaults.standard.set(data, forKey: Self.activeSessionKey)
    }

    // MARK: - Posture persistence

    /// Saves and publishes the sit/stand clock. Called on every change to it —
    /// starting, switching, snoozing — but not on ticks, which invent nothing
    /// the other devices can't derive from the anchor they already have.
    private func postureDidChange() {
        savePostureLocally()
        syncService.pushPosture(sitStandManager.snapshot)
    }

    private func savePostureLocally() {
        guard let data = try? JSONEncoder().encode(sitStandManager.snapshot) else { return }
        UserDefaults.standard.set(data, forKey: Self.postureKey)
    }

    /// Takes the clock from another device. Saved locally too, so a relaunch
    /// here starts from the adopted phase rather than the one we'd drifted to.
    private func adoptRemotePosture(_ state: PostureState) {
        sitStandManager.apply(state)
        savePostureLocally()
    }

    private func restorePosture() {
        guard let data = UserDefaults.standard.data(forKey: Self.postureKey),
              let state = try? JSONDecoder().decode(PostureState.self, from: data)
        else { return }
        sitStandManager.apply(state)
    }

    /// Applies a session change made on another device.
    ///
    /// Deliberately never records to the session log: the device that ended or
    /// switched the session already logged it, and that log syncs by UUID. If
    /// the adopting device logged it too, the same work would appear twice with
    /// two different UUIDs and the merge couldn't tell they were duplicates.
    private func adoptRemoteSession(_ session: Session?) {
        guard session != activeSession else { return }

        _ = sitStandManager.stop()
        timerEngine.stop()
        stopOvertime()

        guard let session else {
            // Ended elsewhere: clear silently.
            activeSession = nil
            UserDefaults.standard.removeObject(forKey: Self.activeSessionKey)
            posturePrompt = nil
            websiteBlocker.deactivate()
            updateMenuBarTitle()
            return
        }

        activeSession = session
        meetingWarningFired = false
        if let data = try? JSONEncoder().encode(session) {
            UserDefaults.standard.set(data, forKey: Self.activeSessionKey)
        }
        if let config = sessionTypeStore.config(for: session.typeId), config.sitStandEnabled {
            sitStandManager.start()
        }
        applyBlockerForSession(typeId: session.typeId)
        if Date() < session.targetEndDate {
            timerEngine.start(until: session.targetEndDate)
        } else {
            beginOvertime()
        }
        updateMenuBarTitle()
    }

    private func restoreActiveSession() {
        guard let data = UserDefaults.standard.data(forKey: Self.activeSessionKey),
              let session = try? JSONDecoder().decode(Session.self, from: data) else { return }
        UserDefaults.standard.removeObject(forKey: Self.activeSessionKey)

        let now = Date()
        // Away long enough that resuming would invent overtime: bank the work
        // up to its planned end and start fresh.
        if now > session.targetEndDate.addingTimeInterval(Self.restoreGrace) {
            let planned = Session(retiming: session, newEnd: session.targetEndDate)
            recordSession(session: planned, elapsed: planned.totalDuration)
            return
        }

        activeSession = session
        if let config = sessionTypeStore.config(for: session.typeId), config.sitStandEnabled {
            sitStandManager.start()
        }
        applyBlockerForSession(typeId: session.typeId)
        if now < session.targetEndDate {
            timerEngine.start(until: session.targetEndDate)
        } else {
            // Its target passed while we were closed, but recently — carry on
            // in overtime exactly as if the app had stayed open.
            beginOvertime()
        }
        persistActiveSession()
        updateMenuBarTitle()
    }

    // MARK: - Reset

    /// Wipes everything this app has stored — locally and in iCloud — and
    /// leaves the app to relaunch into its shipped defaults.
    ///
    /// iCloud is cleared first: a local-only wipe is undone by the very next
    /// fetch, or by the other device re-uploading its copy.
    func resetAllData() {
        // Stop anything that could write on its way out.
        timerEngine.stop()
        stopOvertime()
        _ = sitStandManager.stop()
        activeSession = nil
        isIdleNudgeVisible = false
        posturePrompt = nil
        pendingReflection = nil

        // iCloud first, and sync stays off for the rest of this process: a
        // fetch landing mid-wipe would merge everything straight back.
        syncService.deleteRemoteData()

        // Empty the stores in memory too. Deleting only the files leaves every
        // record still loaded, and the next save writes them all back — which
        // is why the first version of this appeared to do nothing.
        habitStore.clearAll()
        sleepStore.clearAll()
        statsStore.clearAll()
        sessionTypeStore.clearAll()
        preferences.resetToDefaults()
        // Held back until the relaunch the alert asks for: the swept defaults
        // below give a genuine first run next launch, and putting the flow up
        // now — over the Settings sheet the Reset button lives on — would only
        // be in the way of the "data erased" message.
        preferences.hasCompletedOnboarding = true

        // Both domains: the legacy one is still migrated on first launch, so
        // leaving it would resurrect the old session types and blocked sites.
        for domain in [Bundle.main.bundleIdentifier, LegacyDefaults.previousBundleID].compactMap(\.self) {
            guard let defaults = UserDefaults(suiteName: domain) else { continue }
            for key in defaults.dictionaryRepresentation().keys
            where key.hasPrefix("cadence.") || key == "appearanceMode" {
                defaults.removeObject(forKey: key)
            }
        }
        UserDefaults.standard.synchronize()

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        if let dir = appSupport?.appendingPathComponent("Cadence", isDirectory: true) {
            try? FileManager.default.removeItem(at: dir)
        }
    }

    // MARK: - Lifecycle

    func onAppear() {
        statsStore.ensureToday()
        syncService.sync()
        calendarService.refreshNextEvent()
        calendarService.startPeriodicRefresh()
        drainWidgetCommands()
        // Not only on change: a widget added before the app has ever
        // published has nothing to read, and its habit picker would be empty.
        // Ahead of the onboarding guard below, so a first run still publishes
        // — a widget placed before the app was ever opened is exactly the
        // case that needs it.
        publishWidgetSnapshot(immediately: true)

        // On a first run these wait for the end of onboarding: two system
        // permission sheets over a window the user hasn't seen yet explain
        // nothing, and the last step says what they're for.
        guard !isOnboarding else { return }
        requestSystemPermissions()
    }

    /// Asks for the two grants Cadence needs to do its job: the calendar, so a
    /// session can run until the next meeting, and notifications, so it can
    /// say when one is over.
    func requestSystemPermissions() {
        Task { @MainActor in
            await calendarService.requestAccess()
            await notificationService.requestPermission()
        }
    }

    /// An install with history behind it was in use before there was a
    /// first-run flow, so it gets no first run. Judged on data rather than on
    /// a marker key: a logged session, a sleep entry or a ticked habit are all
    /// things only somebody already using Cadence can have.
    private func adoptOnboardingStateForExistingInstalls() {
        guard !preferences.hasCompletedOnboarding else { return }
        let hasSessions = statsStore.allDays.contains { !$0.sessionLog.isEmpty }
        let hasSleep = sleepStore.earliestDate != nil
        let hasHabits = habitStore.earliestCompletionDate != nil
        guard hasSessions || hasSleep || hasHabits else { return }
        preferences.hasCompletedOnboarding = true
    }

    /// Ends the first-run flow, whether it was worked through or skipped —
    /// either way the questions have been answered and don't come back.
    func finishOnboarding() {
        preferences.hasCompletedOnboarding = true
        habitStore.pruneEmptyNames()
        requestSystemPermissions()
    }

    // MARK: - Session Control

    /// Starts a session from the New Session panel. When a session is already
    /// running this acts as a switch: the current session is recorded first.
    func startSession() {
        let duration = resolvedDuration()
        guard duration > 0 else { return }
        guard let config = sessionTypeStore.config(for: selectedTypeId) else { return }

        // Switching ends the outgoing session as surely as End does, so it
        // gets the same prompt — otherwise sessions you switch away from
        // could never be reflected on.
        if let session = activeSession {
            let entry = recordSession(session: session, elapsed: session.elapsed)
            _ = sitStandManager.stop()
            timerEngine.stop()
            if let entry { promptForReflection(entry) }
        }
        stopOvertime()

        let session = Session(typeId: config.id, mode: config.mode, durationSeconds: duration)
        activeSession = session
        meetingWarningFired = false
        timerEngine.start(duration: duration)

        if config.sitStandEnabled {
            sitStandManager.start()
        }

        applyBlockerForSession(typeId: config.id)
        persistActiveSession()
        idleNudger.noteSessionActivity()
        isIdleNudgeVisible = false
        activePanel = nil
        updateMenuBarTitle()
    }

    private func applyBlockerForSession(typeId: String) {
        if !websiteBlocker.activeSites.isEmpty && websiteBlocker.shouldBlock(typeId: typeId) {
            websiteBlocker.activate()
        } else {
            websiteBlocker.deactivate()
        }
    }

    /// "End" — record the session, ask how it went, and drop back to idle.
    func endSession() {
        if let session = activeSession,
           let entry = recordSession(session: session, elapsed: session.elapsed) {
            promptForReflection(entry)
        }
        cleanupSession()
        syncService.push()
    }

    func addFiveMinutes() {
        guard let session = activeSession else { return }
        let newSession = Session(extending: session, additionalSeconds: 5 * 60)
        activeSession = newSession
        isInOvertime = false
        stopOvertime()
        timerEngine.start(until: newSession.targetEndDate)
        persistActiveSession()
        updateMenuBarTitle()
    }

    /// Pull the end time in by five minutes; ends the session if less than a
    /// minute would remain.
    func subtractFiveMinutes() {
        guard let session = activeSession, !isInOvertime else { return }
        let newEnd = session.targetEndDate.addingTimeInterval(-5 * 60)
        guard newEnd.timeIntervalSince(Date()) > 60 else {
            endSession()
            return
        }
        let newSession = Session(retiming: session, newEnd: newEnd)
        activeSession = newSession
        timerEngine.start(until: newEnd)
        persistActiveSession()
        updateMenuBarTitle()
    }

    /// The morning the Sleep Entry panel opens on — today from the + menu, or
    /// the tapped day from a Wakeup row.
    private(set) var sleepEntryDate: Date = Date()

    func openSleepEntry(for date: Date = Date()) {
        sleepEntryDate = date
        activePanel = .sleepEntry
    }

    /// The + menu's "Start Session": records the running session without the
    /// post-session prompt — the user has already said they're on their way
    /// somewhere else — and opens the New Session screen.
    func beginSessionFromMenu() {
        if let session = activeSession {
            recordSession(session: session, elapsed: session.elapsed)
            cleanupSession()
            syncService.push()
        }
        activePanel = .newSession
    }

    /// "Switch" — open the New Session panel primed with the remaining time.
    func beginSwitch() {
        if let session = activeSession {
            let remainingMinutes = Int(session.remaining / 60)
            if remainingMinutes >= 5 {
                selectPreset(Constants.Duration.sessionPresets.min {
                    abs($0 - remainingMinutes) < abs($1 - remainingMinutes)
                } ?? 15)
            }
        }
        activePanel = .newSession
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
            let now = Date()
            return AppState.nextOccurrence(of: untilTime, after: now).timeIntervalSince(now)
        }
        if let minutes = durationMinutes {
            return TimeInterval(minutes) * 60
        }
        return 0
    }

    func selectPreset(_ minutes: Int) {
        durationMinutes = minutes
        isUntilTimeActive = false
        isUntilNextEventActive = false
        isUntilEndOfEventActive = false
    }

    func enterUntilTime() {
        durationMinutes = nil
        isUntilTimeActive = true
        isUntilNextEventActive = false
        isUntilEndOfEventActive = false
    }

    func enterUntilNextEvent() {
        durationMinutes = nil
        isUntilTimeActive = false
        isUntilNextEventActive = true
        isUntilEndOfEventActive = false
    }

    func enterUntilEndOfEvent() {
        durationMinutes = nil
        isUntilTimeActive = false
        isUntilNextEventActive = false
        isUntilEndOfEventActive = true
    }

    /// The next instant whose clock face reads the same hour and minute as
    /// `time`: today's if it is still ahead, otherwise tomorrow's.
    ///
    /// "Until 2:30" means the next 2:30, the way an alarm clock does. Reading
    /// `untilTime` as a plain instant instead is what greyed out Start
    /// Session: the default is stamped with the day the app launched, so once
    /// it had been running past that hour the target was in the past — a zero
    /// duration, from a field showing a perfectly ordinary time.
    static func nextOccurrence(of time: Date, after now: Date = Date()) -> Date {
        let cal = Calendar.current
        let parts = cal.dateComponents([.hour, .minute], from: time)
        return cal.nextDate(
            after: now,
            matching: DateComponents(hour: parts.hour, minute: parts.minute),
            matchingPolicy: .nextTime
        ) ?? time
    }

    /// Called when the New Session panel opens: an app left running for hours
    /// would otherwise offer a default time that has already gone by, which
    /// now reads as "tomorrow" rather than the hour or so the user expects.
    func refreshUntilTimeIfStale(now: Date = Date()) {
        guard untilTime <= now else { return }
        untilTime = AppState.nextTopOfHour(from: now)
    }

    static func nextTopOfHour(from now: Date = Date()) -> Date {
        let cal = Calendar.current
        guard let next = cal.date(byAdding: .hour, value: 1, to: cal.date(bySetting: .minute, value: 0, of: now) ?? now) else {
            return now.addingTimeInterval(3600)
        }
        // If we're already at :00, jump to the next hour
        return next > now ? next : next.addingTimeInterval(3600)
    }

    // MARK: - Next-session suggestions

    /// The session type Cadence recommends next: alternate focus and breaks,
    /// slot meetings when the calendar says so, and steer within each mode
    /// toward the type furthest from its daily goal — so every goal gets met
    /// without the user planning anything.
    func suggestedNextSession(at now: Date = Date()) -> SessionSuggestion? {
        guard preferences.suggestionsEnabled else { return nil }
        statsStore.ensureToday()
        let stats = statsStore.today
        let types = sessionTypeStore.orderedTypes
        func remaining(_ config: SessionTypeConfig) -> Int {
            max(0, config.dailyGoalMinutes - stats.minutes(for: config.id))
        }

        // Keeps a suggested block from overrunning the next calendar event —
        // unless the user would rather the calendar stayed out of it.
        func fitBeforeNextEvent(_ minutes: Int) -> Int {
            guard preferences.suggestionsFollowCalendar,
                  let seconds = calendarService.durationUntilNextEvent else { return minutes }
            return max(1, min(minutes, Int(seconds / 60)))
        }

        // What to do when the current session ends — or now, when idle. This is
        // the vantage point for the "up next" suggestion, so a meeting the
        // active session already covers is looked past, not re-recommended.
        let reference = activeSession?.targetEndDate ?? now

        // A meeting is in progress at, or starts within a few minutes of, the
        // reference point: recommend a Meeting session running until it ends,
        // rather than a timed block that would overrun it. A meeting the
        // active session already covers ends at ~reference, so it's excluded via
        // `coveredTolerance` — otherwise back-to-back meetings would re-surface
        // the one just finishing instead of the next one.
        let coveredTolerance: TimeInterval = 2 * 60
        let imminentWindow: TimeInterval = 5 * 60
        if preferences.suggestionsFollowCalendar,
           let meeting = calendarService.timedEventsToday
            .sorted(by: { $0.startDate < $1.startDate })
            .first(where: { $0.endDate > reference + coveredTolerance
                && $0.startDate.timeIntervalSince(reference) < imminentWindow }),
           let meetingType = types.first(where: { $0.id == "meeting" })
               ?? types.first(where: { $0.mode == .focus }) {
            let seconds = meeting.endDate.timeIntervalSince(reference)
            let title = meeting.title
            return SessionSuggestion(
                config: meetingType,
                minutes: max(1, Int((seconds / 60).rounded())),
                reason: title.map { "Until “\($0)” ends" } ?? "Until your meeting ends"
            )
        }

        // The session this suggestion follows: the active one, or when idle
        // the most recently finished one today.
        let previousTypeId = activeSession?.typeId
            ?? stats.sessionLog.max(by: { $0.endDate < $1.endDate })?.category
        let afterFocus = previousTypeId
            .flatMap { sessionTypeStore.displayConfig(for: $0)?.mode } == .focus

        // After focus: a break, preferring the type furthest from its goal.
        // Sized to chip away at the goal without ballooning the break.
        if afterFocus {
            let breaks = types.filter { $0.mode == .break }
            let pick = breaks.filter { remaining($0) > 0 }.max { remaining($0) < remaining($1) }
                ?? breaks.first
            if let pick {
                // A break stretched to chip away at its goal, but no more
                // than five minutes past the length you asked breaks to be.
                let minutes = remaining(pick) > 0
                    ? min(max(remaining(pick), 5), preferences.breakBlockMinutes + 5)
                    : preferences.breakBlockMinutes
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
                ? min(max(left, 15), preferences.focusBlockMinutes)
                : preferences.focusBlockMinutes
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
            sessionTypeStore.displayConfig(for: $0.category)?.mode == .break
        }
        return hasBreakToday
            ? "It’s been \(minutes) min since your last break"
            : "No breaks yet today — \(minutes) min and counting"
    }

    func minutesSinceLastBreak(at now: Date = Date()) -> Int? {
        let log = statsStore.today.sessionLog
        if let lastBreakEnd = log
            .filter({ sessionTypeStore.displayConfig(for: $0.category)?.mode == .break })
            .map(\.endDate).max() {
            return max(0, Int(now.timeIntervalSince(lastBreakEnd) / 60))
        }
        var starts = log.map(\.startDate)
        if let active = activeSession { starts.append(active.startDate) }
        guard let dayStart = starts.min() else { return nil }
        return max(0, Int(now.timeIntervalSince(dayStart) / 60))
    }

    /// Records the finished (or still-running) session and immediately starts
    /// the suggested next one. Used by the "Recommend next" row.
    func startSuggestedSession() {
        guard let suggestion = suggestedNextSession() else { return }
        selectedTypeId = suggestion.config.id
        selectPreset(suggestion.minutes)
        startSession()
    }

    // MARK: - Posture

    func acceptPostureSwitch() {
        sitStandManager.toggle()
        posturePrompt = nil
    }

    func dismissPosturePrompt() {
        sitStandManager.dismissPrompt()
        posturePrompt = nil
    }

    // MARK: - Idle nudge

    /// Called by IdleNudger: at the computer during work hours with no
    /// session running. Shown in place of the Day view's idle row.
    func showIdleNudge() {
        guard idleNudgesEnabled, activeSession == nil else { return }
        mode = .day
        isIdleNudgeVisible = true
        bringWindowToFront?()
    }

    func dismissIdleNudge() {
        isIdleNudgeVisible = false
        idleNudger.noteSessionActivity()
    }

    // MARK: - Private

    private func setupCallbacks() {
        timerEngine.onTick = { [weak self] _ in
            guard let self else { return }
            self.sitStandManager.tick()
            self.updateMenuBarTitle()
            self.checkMeetingWarning()
        }

        timerEngine.onComplete = { [weak self] in
            guard let self, let session = self.activeSession else { return }
            self.notificationService.sendSessionComplete(mode: session.mode)
            self.beginOvertime()
        }

        sitStandManager.onChange = { [weak self] in
            self?.postureDidChange()
        }

        sitStandManager.onPromptSwitch = { [weak self] suggestedPhase in
            guard let self else { return }
            self.posturePrompt = suggestedPhase
            self.notificationService.sendPostureSwitch(to: suggestedPhase)
            self.bringWindowToFront?()
        }
    }

    /// The planned time is up, but the session keeps accruing until the user
    /// moves on — matching the old completion-screen overtime behavior.
    private func beginOvertime() {
        isInOvertime = true
        bringWindowToFront?()
        overtimeTimer?.invalidate()
        overtimeTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.sitStandManager.tick()
            self.updateMenuBarTitle()
        }
        updateMenuBarTitle()
    }

    private func stopOvertime() {
        isInOvertime = false
        overtimeTimer?.invalidate()
        overtimeTimer = nil
    }

    /// Logs the session and returns its entry, or nil when it was too short
    /// to keep — which is also the signal not to ask how it went.
    @discardableResult
    private func recordSession(session: Session, elapsed: TimeInterval) -> SessionEntry? {
        // Drop trivially short sessions so they don't clutter the day's log.
        guard elapsed > 120 else { return nil }
        switch session.mode {
        case .focus:
            // The sit/stand timer is shared across focus-mode sessions, so
            // record only the standing accrued during this session.
            let standingTime = sitStandManager.consumeStandingForRecord()
            return statsStore.recordFocusSession(durationSeconds: elapsed, standingSeconds: standingTime, typeId: session.typeId, startDate: session.startDate)
        case .break:
            return statsStore.recordBreakSession(durationSeconds: elapsed, typeId: session.typeId, startDate: session.startDate)
        }
    }

    // MARK: - Post-session reflection

    /// Puts the reflection prompt up for a session that just finished — for
    /// the types that asked to be asked.
    ///
    /// Switching the prompt off for a type silences it and nothing else: the
    /// session is logged either way, and `editReflection` still opens the same
    /// form from the day's list, so a Meeting you normally wouldn't write up
    /// can still be written up on the day one is worth a note.
    private func promptForReflection(_ entry: SessionEntry) {
        let wantsPrompt = sessionTypeStore.displayConfig(for: entry.category)?.reflectionEnabled ?? true
        guard wantsPrompt else { return }
        pendingReflection = PendingReflection(
            entryId: entry.id,
            typeId: entry.category,
            startDate: entry.startDate,
            endDate: entry.endDate,
            initialReflection: nil,
            source: .completedSession
        )
        bringWindowToFront?()
    }

    /// Opens an empty form with nothing behind it — a thought worth recording
    /// that no session prompted, or a meal.
    func beginNewEntry(kind: PendingReflection.Kind = .regular) {
        let now = Date()
        activePanel = nil
        pendingReflection = PendingReflection(
            entryId: UUID(),
            typeId: "",
            startDate: now,
            endDate: now,
            initialReflection: nil,
            source: .newEntry,
            isNote: true,
            kind: kind
        )
        bringWindowToFront?()
    }

    /// Reopens the reflection form from a Day or Summary list row. Sessions
    /// without a reflection open an empty form, so an earlier Skip can be
    /// filled in later too.
    func editReflection(for entry: SessionEntry) {
        pendingReflection = PendingReflection(
            entryId: entry.id,
            typeId: entry.category,
            startDate: entry.startDate,
            endDate: entry.endDate,
            initialReflection: entry.reflection,
            source: .summaryEdit,
            isNote: entry.isNote,
            // A meal reopens in the form it was written with; the questions
            // it answered aren't on the regular one.
            kind: entry.isFood ? .food : .regular
        )
        bringWindowToFront?()
    }

    /// Save on the prompt. An untouched just-completed form saves nothing, so
    /// it reads the same as Skip. In edit mode, an empty reflection acts as a
    /// dated clearing marker so another device cannot resurrect old answers.
    /// `date` overrides when a standalone entry is filed — a meal written up
    /// after the fact still lands at the time it was eaten.
    func saveReflection(_ reflection: SessionReflection, at date: Date? = nil) {
        guard let pending = pendingReflection else { return }
        switch pending.source {
        case .newEntry:
            // Nothing was written, so there is nothing to file — an empty
            // standalone entry would be a timestamp and no content.
            guard !reflection.isEmpty else { break }
            statsStore.recordNote(reflection, at: date ?? pending.startDate)
            syncService.push()
        case .completedSession, .summaryEdit:
            if !reflection.isEmpty || pending.isEditingSummary {
                statsStore.setReflection(reflection, forEntry: pending.entryId)
                syncService.push()
            }
        }
        pendingReflection = nil
    }

    func dismissReflection() {
        pendingReflection = nil
    }

    /// Deletes the logged entry behind the open reflection form — the
    /// confirmed "Delete Entry" press — and closes the form.
    func deleteReflectionEntry() {
        guard let pending = pendingReflection else { return }
        statsStore.deleteEntry(id: pending.entryId, sessionTypeStore: sessionTypeStore)
        syncService.push()
        pendingReflection = nil
    }

    private func cleanupSession() {
        // Nothing left to expand once the session is over.
        if activePanel == .activeSession { activePanel = nil }
        _ = sitStandManager.stop()
        timerEngine.stop()
        stopOvertime()
        activeSession = nil
        persistActiveSession()
        posturePrompt = nil
        menuBarIcon = "clock.fill"
        menuBarTimerText = nil
        calendarService.refreshNextEvent()
        websiteBlocker.deactivate()
        idleNudger.noteSessionActivity()
    }

    private func updateMenuBarTitle() {
        guard let session = activeSession else {
            menuBarIcon = "clock.fill"
            menuBarTimerText = nil
            return
        }
        menuBarIcon = sessionTypeStore.config(for: session.typeId)?.icon ?? "clock.fill"
        if isInOvertime {
            menuBarTimerText = TimeFormatting.sessionClock(session.overtime, isOvertime: true)
        } else if timerEngine.isRunning {
            menuBarTimerText = TimeFormatting.sessionClock(timerEngine.remaining)
        } else {
            menuBarTimerText = nil
        }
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

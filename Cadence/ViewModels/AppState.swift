import SwiftUI

/// The pages: Home, the first page; the Day and the habits, which sit beside
/// it in the tab bar along the app's foot; and the pages Home's cards open —
/// the nights, the last twenty-eight days' sessions, every note, and the
/// Summary of everything on record. The windows roll, ending today, rather
/// than running calendar weeks and months, so only the Day page and the
/// Summary step between dates.
enum AppMode: String, CaseIterable, Identifiable, Hashable {
    case home, day, habit, sleep, notes, summary

    var id: String { rawValue }

    var label: String {
        switch self {
        case .home: "Home"
        case .day: "Today"
        case .habit: "Habits"
        case .sleep: "Sleep"
        case .notes: "Notes"
        case .summary: "Summary"
        }
    }

    /// The tab bar's pages: Home, the Day, and the habits while they're
    /// switched on. Everything else — the nights among them — opens from
    /// Home.
    static func tabs(_ preferences: PreferencesStore) -> [AppMode] {
        [.home, .day] + (preferences.habitsEnabled ? [.habit] : [])
    }

    var isTab: Bool { [.home, .day, .habit].contains(self) }

    /// What the tab bar calls it: "Day" rather than "Today", since the page
    /// steps back through every other day too.
    var tabLabel: String { self == .day ? "Day" : label }

    var tabIcon: String {
        switch self {
        case .home: "house"
        case .day: "calendar"
        case .habit: "face.smiling"
        case .sleep: "moon"
        default: "circle"
        }
    }
}

/// Search and Settings: pages of their own, reached from the corner of every
/// page and left by going back — not panels rising over the page. The habits'
/// editor too, reached from the Habits page's Edit and from the habit
/// checklist.
enum UtilityPage: Hashable {
    case search, settings, habits

    var title: String {
        switch self {
        case .search: "Search"
        case .settings: "Settings"
        case .habits: "Edit Habits"
        }
    }
}

#if os(iOS)
/// What a tab's navigation stack can hold over its first page: a page Home's
/// cards open, or Search, Settings or the habits' editor.
enum PhoneRoute: Hashable {
    case page(AppMode)
    case utility(UtilityPage)

    var isUtility: Bool {
        if case .utility = self { return true }
        return false
    }
}

#endif

/// The full-screen panel currently open, if any.
enum ActivePanel {
    case newSession
    case habitEntry
    case sleepEntry
    /// The running session blown up to a full page.
    case activeSession
    /// The morning: what kind of day it is, and the plan for it.
    case morning
    /// The day's end: what happened, and a line about it.
    case wrapUp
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

    let entryId: UUID
    let typeId: String
    let startDate: Date
    let endDate: Date
    let initialReflection: SessionReflection?
    let source: Source
    /// True when there is no session behind this, either because it's being
    /// written now or because it was written that way earlier.
    let isNote: Bool

    init(entryId: UUID, typeId: String, startDate: Date, endDate: Date,
         initialReflection: SessionReflection?, source: Source, isNote: Bool = false) {
        self.entryId = entryId
        self.typeId = typeId
        self.startDate = startDate
        self.endDate = endDate
        self.initialReflection = initialReflection
        self.source = source
        self.isNote = isNote
    }

    var id: UUID { entryId }
    var durationSeconds: TimeInterval { endDate.timeIntervalSince(startDate) }
    var isEditingSummary: Bool { source == .summaryEdit }
}

/// Where today's day planner stands: the Day page's status row and the Day
/// Planner sheet both read it.
enum DayPlannerStatus: Equatable {
    /// Not started today — or the planner isn't on where this is.
    case notStarted
    /// Started, finishing at this minute of the day.
    case running(untilMinute: Int)
    /// Started, its prompts held until then.
    case paused(until: Date)
    /// "End my day" was pressed.
    case ended(at: Date)
    /// Another device holds today — "Mac".
    case elsewhere(device: String)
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
    var mode: AppMode = .home
    var activePanel: ActivePanel?

    /// The day the Day page is showing. It is the only page that navigates:
    /// the summaries are windows ending today and have nowhere to step to.
    /// It cannot be set past the present — the pages show what happened, and
    /// today is the end of it. Not persisted: where you had paged to is a
    /// property of this sitting with the app, not of the data.
    private(set) var selectedDay: Date = Calendar.current.startOfDay(for: Date())
    /// The day it was when `selectedDay` was last chosen. A new day since
    /// means a new sitting: the page goes back to today.
    private var selectedOn: Date = Calendar.current.startOfDay(for: Date())

    var isSelectedDayToday: Bool {
        selectedDay == Calendar.current.startOfDay(for: Date())
    }

    func selectDay(_ date: Date, now: Date = Date()) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        selectedDay = min(calendar.startOfDay(for: date), today)
        selectedOn = today
    }

    /// Opening the app the next morning — or leaving it open past midnight —
    /// lands on the new today, not on yesterday still labelled "Today".
    /// Nothing observed changes at midnight by itself, so this is asked on
    /// coming to the front and on the plan's minute tick.
    func catchUpToToday(now: Date = Date()) {
        let today = Calendar.current.startOfDay(for: now)
        guard selectedOn != today else { return }
        selectDay(today, now: now)
    }

    func stepDay(by days: Int) {
        guard let stepped = Calendar.current.date(byAdding: .day, value: days, to: selectedDay)
        else { return }
        selectDay(stepped)
    }

    /// The earliest day anything was recorded on — where the All page starts.
    /// Read across every store, since a day may hold nothing but a habit tick
    /// or a night's sleep. Nil until something has been logged, which the All
    /// page reads as "today".
    var firstRecordedDay: Date? {
        HomeSummary.firstRecordedDay(statsStore: statsStore, sleepStore: sleepStore,
                                     habitStore: habitStore)
    }

    /// Everything back to the first day shows: bought, or early.
    var hasFullHistory: Bool {
        unlockStore.hasFullHistory(firstRecordedDay: firstRecordedDay)
    }

    /// The first day shown in full, while anything before it is locked —
    /// see `HistoryWindow`. Nil when nothing is.
    func historyLockedBefore(now: Date = Date()) -> Date? {
        let first = firstRecordedDay
        return HistoryWindow.lockedBefore(firstRecordedDay: first,
                                          hasFullHistory: unlockStore.hasFullHistory(firstRecordedDay: first),
                                          today: now)
    }

    /// Whether a page running `start` through `end` — one day, if no end is
    /// given — falls wholly before the window, and so waits behind the
    /// unlock card rather than showing any of itself.
    func isHistoryLocked(from start: Date, through end: Date? = nil, now: Date = Date()) -> Bool {
        guard let lockedBefore = historyLockedBefore(now: now) else { return false }
        return Calendar.current.startOfDay(for: end ?? start) < lockedBefore
    }

    /// Jumps to one day on the Day page from wherever the app was — a search
    /// hit tapped, say. Closes whatever panel was open, since the day is
    /// what was asked for.
    func showDay(_ date: Date) {
        activePanel = nil
        closeUtility()
        mode = .day
        #if os(iOS)
        // The Day's own tab, at its first page.
        tab = .day
        tabPaths[.day] = []
        #endif
        selectDay(date)
    }

    /// Goes to one of the tab bar's pages, as tapping its tab does.
    func showTab(_ page: AppMode) {
        if page == .day {
            showDay(Date())
            return
        }
        mode = page
        #if os(iOS)
        tab = page
        #endif
    }

    /// dayKey → that day's stats, for the pages that read a stretch of days at
    /// once.
    /// Every saved day, as the app shows it — see `SessionTypeStore.shown`.
    var statsByDay: [String: DailyStats] {
        Dictionary(uniqueKeysWithValues: statsStore.allDays.map { ($0.date, sessionTypeStore.shown($0)) })
    }

    /// Today's log as the app shows it. It lives on `today` until it saves,
    /// so it's read from there rather than from the history.
    var todayStats: DailyStats { sessionTypeStore.shown(statsStore.today) }

    /// One day as the app shows it, today's live log included.
    func stats(forDayKey key: String) -> DailyStats? {
        if statsStore.today.date == key { return todayStats }
        return statsStore.allDays.first { $0.date == key }.map(sessionTypeStore.shown)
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

    /// The phone's + menu, a card of rows springing up out of its +. The Mac
    /// hangs it off the button as a popover instead.
    var isAddMenuOpen = false

    #if os(iOS)
    /// The tab showing in the phone's tab bar.
    var tab: AppMode = .home
    /// Each tab's own navigation stack — kept here so Search and Settings can
    /// be pushed from any page, and a search hit can go straight to its day.
    var tabPaths: [AppMode: [PhoneRoute]] = [:]

    /// The stack of the tab showing.
    var path: [PhoneRoute] {
        get { tabPaths[tab] ?? [] }
        set { tabPaths[tab] = newValue }
    }

    /// A tab tapped in the bar: over to it — or, tapped again while it's
    /// showing, back to its first page, as the system's tab bars do.
    func selectTab(_ page: AppMode) {
        isAddMenuOpen = false
        if page == tab {
            tabPaths[page] = []
        }
        tab = page
        mode = page
    }
    #else
    /// Search or Settings, standing in for the page while it's open.
    var utilityPage: UtilityPage?
    #endif

    /// Opens Search or Settings over whatever page is showing — at once,
    /// with no slide: they're places to look something up, not a step
    /// further into the app.
    func openUtility(_ page: UtilityPage) {
        #if os(iOS)
        if page == .habits {
            // A step further into the habits, so it slides in as one.
            path.append(.utility(page))
            return
        }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { path.append(.utility(page)) }
        #else
        utilityPage = page
        #endif
    }

    /// Back from Search or Settings to the page they were opened over.
    func closeUtility() {
        #if os(iOS)
        for key in tabPaths.keys {
            tabPaths[key]?.removeAll(where: \.isUtility)
        }
        #else
        utilityPage = nil
        #endif
    }

    // MARK: - Posture prompt (inline banner in the Day bottom bar)
    var posturePrompt: PosturePhase? {
        didSet { updatePromptPanel() }
    }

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
    /// What each day was — home or office, usual or not.
    let dayContextStore: DayContextStore
    /// What Cadence offered and what you did about it, for learning from.
    let pilotLog: PilotLog
    /// The ideal day, one per day type.
    let dayTemplateStore: DayTemplateStore
    /// The one purchase, and who doesn't need it.
    let unlockStore: UnlockStore

    // MARK: - The day's plan
    /// Today's plan, once the day has been started. Never edited: recomputed
    /// from scratch whenever anything it depends on changes — see
    /// `refreshPlan`.
    private(set) var todayPlan: DayPlan?
    private var todayPlanDayKey: String?
    private var planTimer: Timer?
    /// Closing the morning sheet without answering holds it off for a while,
    /// not for the day.
    private var morningDeferredUntil: Date?
    /// The last time a replan moved something you'd already seen, until it's
    /// acknowledged or undone.
    private(set) var planChange: PlanChange?
    /// Anchors put back with Undo, for the rest of the day.
    private var pinnedAnchors: [String: Date] = [:]

    // MARK: - The day on another device
    /// What another device last published about today: its plan, the session
    /// it's running, and whether it holds the day. Drawn here — the plan as
    /// today's, the session as running elsewhere — while it does.
    private(set) var remoteLive: LiveDay?
    static let remoteLiveKey = "cadence.remoteLive"
    /// How far past its end a session elsewhere still shows as running. A
    /// session runs on into overtime until it's ended, but past this it was
    /// probably left behind, not worked through.
    private static let remoteOvertimeLimit: TimeInterval = 2 * 60 * 60
    /// This device's claim on today, once it has started the day, a session,
    /// or taken over. Kept so a relaunch still knows it holds the day.
    private(set) var dayClaim: DayClaim?
    static let dayClaimKey = "cadence.dayClaim"

    // MARK: - Autopilot state
    /// What the plan says to do next, put to you: counting down to its time,
    /// then waiting there. Nothing changes until you answer it — a session
    /// you don't switch out of carries on as what it is, into overtime.
    struct PilotOffer: Equatable {
        let action: Autopilot.Action
        /// The block it's about: what to switch to, the appointment to leave
        /// for, or the day's end.
        let block: PlannedBlock
        /// When it's time — the countdown runs to here, then the prompt waits.
        let dueAt: Date
    }
    private(set) var pilotOffer: PilotOffer? {
        didSet { updatePromptPanel() }
    }
    /// Anchors skipped for now, by the day they were skipped on: each placed
    /// no earlier than its time here, so Skip moves a workout later in the
    /// day rather than out of it. "Not today" is the day's own record
    /// (`DayContext.droppedAnchors`), since it has to outlast a relaunch.
    private var deferredAnchors: (dayKey: String, notBefore: [String: Date])?
    /// How far Skip moves an anchor back.
    static let anchorSkipDelay: TimeInterval = 60 * 60
    /// Skip and +10m hold the autopilot off until then.
    private var pilotQuietUntil: Date?
    private(set) var pilotPausedUntil: Date?
    private var pilotTimer: Timer?
    /// Back after a stretch away with nothing running: what was it?
    struct AwaySpan: Equatable {
        let from: Date
        let to: Date
        /// The types it's most likely to have been, likeliest first.
        let typeIds: [String]
    }
    private(set) var awayReturn: AwaySpan? {
        didSet { updatePromptPanel() }
    }
    /// When input stopped, while it's still stopped.
    private var awaySince: Date?

    // MARK: - Learning state
    /// Learning reads the whole pilot log, so it's worked out at most every
    /// few minutes rather than on every view update.
    @ObservationIgnored private var learningCache: [DayType: (at: Date, learning: Learning)] = [:]
    /// Your answers to what was learned: values you chose to keep your own
    /// over, and suggestions put away for a while.
    struct LearningChoices: Codable {
        var kept: [String: Int] = [:]
        var hiddenUntil: [String: Date] = [:]
    }
    private(set) var learningChoices: LearningChoices = {
        guard let data = UserDefaults.standard.data(forKey: "cadence.learningChoices"),
              let choices = try? JSONDecoder().decode(LearningChoices.self, from: data) else { return LearningChoices() }
        return choices
    }()

    // MARK: - Breaks state
    #if os(macOS)
    private let breakOverlay = BreakOverlay()
    /// Music during a break; Settings reads it for the playlist picker.
    let breakMusic = BreakMusic()
    #endif
    /// The break's own sound, and the clock its light breathes by.
    let breathingLoop = BreathingLoop()
    #if os(iOS)
    /// The loop was playing when the app went into the background, where
    /// the phone silences it.
    @ObservationIgnored private var loopResumesOnReturn = false
    @ObservationIgnored private var backgroundObservers: [NSObjectProtocol] = []
    #endif
    /// Hands went back to the keyboard during this break.
    private(set) var breakInterrupted = false

    // MARK: - Prompt panel state
    #if os(macOS)
    private let promptPanel = PromptPanel()
    #endif
    /// What the panel last put up, so a sound plays for something new and
    /// not for every tick of a countdown.
    @ObservationIgnored private var shownInterruptionKey: String?
    private let notificationService = NotificationService.shared
    #if os(iOS)
    /// The running session on the Lock Screen and in StandBy.
    @ObservationIgnored private let sessionActivity = SessionActivityService()
    #endif
    /// Whether this device ran days at the last settings change — so turning
    /// the phone's switch off can hand today back.
    @ObservationIgnored private var ranDayHere = false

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

    /// Keeps sit/stand ticking and the menu bar fresh once the countdown
    /// engine has completed but the session is still running in overtime.
    private var overtimeTimer: Timer?

    init(
        statsStore: StatsStore = StatsStore(),
        habitStore: HabitStore = HabitStore(),
        sleepStore: SleepStore = SleepStore(),
        sessionTypeStore: SessionTypeStore = SessionTypeStore(),
        preferences: PreferencesStore = PreferencesStore(),
        syncService: SyncService? = nil,
        // In memory under tests, like sync: a test that reached these would
        // write its fixtures into the real files.
        dayContextStore: DayContextStore = DayContextStore(persisted: !SyncService.isRunningTests),
        pilotLog: PilotLog = PilotLog(fileURL: SyncService.isRunningTests ? nil : PilotLog.defaultURL),
        dayTemplateStore: DayTemplateStore = DayTemplateStore(persisted: !SyncService.isRunningTests),
        unlockStore: UnlockStore = UnlockStore()
    ) {
        self.preferences = preferences
        self.unlockStore = unlockStore
        self.dayContextStore = dayContextStore
        self.pilotLog = pilotLog
        self.dayTemplateStore = dayTemplateStore
        self.statsStore = statsStore
        self.habitStore = habitStore
        self.sleepStore = sleepStore
        self.sessionTypeStore = sessionTypeStore
        self.syncService = syncService ?? SyncService.makeDefault()
        self.syncService.attach(habitStore: habitStore, sleepStore: sleepStore,
                                statsStore: statsStore, sessionTypeStore: sessionTypeStore,
                                dayContextStore: dayContextStore,
                                dayTemplateStore: dayTemplateStore)
        // Before the first fetch can deliver one, and from disk first: the
        // engine only sends what changed, so a relaunch would otherwise show
        // nothing until the other device next published.
        if !SyncService.isRunningTests {
            remoteLive = UserDefaults.standard.data(forKey: Self.remoteLiveKey)
                .flatMap { try? JSONDecoder().decode(LiveDay.self, from: $0) }
            dayClaim = UserDefaults.standard.data(forKey: Self.dayClaimKey)
                .flatMap { try? JSONDecoder().decode(DayClaim.self, from: $0) }
        }
        self.syncService.onLiveDay = { [weak self] data in self?.receiveLiveDay(data) }
        if !SyncService.isRunningTests {
            // Pushes bring changes in seconds; this is for the one that
            // doesn't arrive. The phone only polls while it's open, the Mac
            // all day, so the Mac's is the gentler.
            // Quicker while this device runs the day — a session or a plan
            // here — so a Take over elsewhere is heard in seconds even when
            // its push doesn't come.
            let runningDay = { [weak self] () -> Bool in
                guard let self else { return false }
                return self.holdsDay() && (self.activeSession != nil || self.todayPlan != nil)
            }
            #if os(iOS)
            self.syncService.startPolling(every: 60, quickly: runningDay)
            #else
            self.syncService.startPolling(every: 5 * 60, quickly: runningDay)
            #endif
        }
        setupCallbacks()
        observeStoresForWidgets()
        // Anything ticked in a widget since this process last ran, before the
        // first publish — so the snapshot that goes out is already the truth
        // and the overlay clears in the same beat.
        drainWidgetCommands()
        WidgetCommandQueue.observe { [weak self] in self?.drainWidgetCommands() }
        statsStore.pruneShortSessions(maxSeconds: 120, sessionTypeStore: sessionTypeStore)
        statsStore.removeDuplicateSessions()
        // Before the session: restoring one starts the clock, which then picks
        // up where this left it rather than at the top of a fresh phase.
        restorePosture()
        restoreActiveSession()
        // Taken by another device while this one was closed: what it was
        // running goes the way it would have had it been open.
        if preferences.runsDayHere, dayClaim != nil, let live = dayRunElsewhere() {
            letGoOfDay(to: live)
        }
        notificationService.onReminderAction = { [weak self] kind, action, info in
            self?.handleReminderAction(kind, action, info)
        }
        idleNudger.attach(to: self)
        idleNudger.start()
        adoptOnboardingStateForExistingInstalls()
        // Bought, refunded or previewing changes what the widgets may show.
        unlockStore.onChange = { [weak self] in self?.publishWidgetSnapshot() }
        // After restorePosture: a clock adopted from another device brings its
        // own ratio, and this device's setting is what should win between
        // sessions. Re-applied on every later change through the callback.
        sitStandManager.setLimits(preferences.postureLimits)
        ranDayHere = preferences.runsDayHere
        preferences.onChange = { [weak self] in
            guard let self else { return }
            self.sitStandManager.setLimits(self.preferences.postureLimits)
            if self.ranDayHere, !self.preferences.runsDayHere { self.releaseDay() }
            self.ranDayHere = self.preferences.runsDayHere
            // Block lengths and the home day's hours both shape the plan.
            self.refreshPlan()
        }
        calendarService.onTodayEventsChanged = { [weak self] in self?.refreshPlan() }
        // The plan starts from "now", so it has to keep up with it.
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            self?.catchUpToToday()
            self?.refreshPlan()
        }
        RunLoop.main.add(timer, forMode: .common)
        planTimer = timer
        #if os(iOS)
        // The phone cuts the sound when the app goes; coming back mid-break
        // brings it back, from wherever the breath has got to.
        backgroundObservers = [
            NotificationCenter.default.addObserver(
                forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.loopResumesOnReturn = self.breathingLoop.isPlaying
                self.breathingLoop.stop()
            },
            NotificationCenter.default.addObserver(
                forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
            ) { [weak self] _ in
                guard let self, self.loopResumesOnReturn else { return }
                self.loopResumesOnReturn = false
                // The timer may not have caught up yet: the break's own end
                // says whether it's still on.
                if self.isOnNothingBreak, let session = self.activeSession, session.targetEndDate > Date() {
                    self.breathingLoop.start()
                }
            },
        ]
        #endif
        #if os(macOS)
        // In front of Cadence's own window its bar says it all; behind it,
        // the panel does.
        promptPanel.onActivationChange = { [weak self] in self?.updatePromptPanel() }
        #endif
        refreshPlan()
        // Often enough that a countdown lands on its boundary, cheap enough
        // not to matter: a plan lookup and one read of the input clock. Not
        // under tests, which drive `pilotTick` themselves — a real one firing
        // mid-test would start sessions from the real keyboard.
        if !SyncService.isRunningTests {
        let pilot = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            #if os(macOS)
            self?.pilotTick(secondsSinceInput: IdleNudger.secondsSinceLastInput())
            // Music can be paused or started from anywhere; the break's
            // button should say which it'll do.
            if self?.isOnNothingBreak == true { self?.breakMusic.refreshPlayerState() }
            #else
            // The phone's timers only run while it's in front — which is
            // someone looking at it. Away from the app, the prompts are the
            // notifications `PhoneReminders` scheduled.
            self?.pilotTick(secondsSinceInput: 0)
            #endif
        }
        RunLoop.main.add(pilot, forMode: .common)
        pilotTimer = pilot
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
        // Siri's phrases name each habit and session type, so a rename or a
        // new one has to reach it too.
        let refreshPhrases = { (existing: (() -> Void)?) -> () -> Void in
            { existing?(); AppState.refreshSiriPhrases() }
        }
        habitStore.onChange = refreshPhrases(habitStore.onChange)
        sessionTypeStore.onChange = refreshPhrases(sessionTypeStore.onChange)
    }

    /// Hands Siri the current habit and session-type names for the phrases
    /// that name them. Not under tests, which have no business telling the
    /// system anything.
    static func refreshSiriPhrases() {
        guard !SyncService.isRunningTests else { return }
        LanternShortcuts.updateAppShortcutParameters()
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
            active: activeSession, suggestion: suggestedNextSession(),
            lockedBefore: historyLockedBefore()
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
        // Every start, end, extend and switch comes through here, so this is
        // the one place the widgets' copy of the running session has to be
        // refreshed from. It stays on this device: each device runs its own
        // session, and only what's logged syncs.
        defer {
            publishWidgetSnapshot()
            publishLiveDay()
            // A session change is something done — here, or from a button —
            // so nothing it answered should still arrive.
            updateReminders(force: true)
        }
        guard let activeSession, let data = try? JSONEncoder().encode(activeSession) else {
            UserDefaults.standard.removeObject(forKey: Self.activeSessionKey)
            return
        }
        UserDefaults.standard.set(data, forKey: Self.activeSessionKey)
    }

    // MARK: - Posture persistence

    /// Saves the sit/stand clock, so a relaunch resumes the phase rather than
    /// restarting it. Called on every change to it — starting, switching,
    /// snoozing — but not on ticks, which the anchor already accounts for.
    private func postureDidChange() {
        savePostureLocally()
        publishLiveDay()
        updateReminders(force: true)
    }

    private func savePostureLocally() {
        guard let data = try? JSONEncoder().encode(sitStandManager.snapshot) else { return }
        UserDefaults.standard.set(data, forKey: Self.postureKey)
    }

    private func restorePosture() {
        guard let data = UserDefaults.standard.data(forKey: Self.postureKey),
              var state = try? JSONDecoder().decode(PostureState.self, from: data)
        else { return }
        // Whatever prompt was up went with the quit; a phase still over its
        // limit asks again rather than counting as answered.
        state.promptFired = false
        sitStandManager.apply(state)
    }

    private func restoreActiveSession() {
        guard let data = UserDefaults.standard.data(forKey: Self.activeSessionKey),
              let session = try? JSONDecoder().decode(Session.self, from: data) else { return }
        UserDefaults.standard.removeObject(forKey: Self.activeSessionKey)

        let now = Date()
        // Taken by another device while this one was closed, as far as this
        // one has heard: the session it took is that device's to log; one it
        // didn't take ran here only until it took the day.
        if preferences.runsDayHere, let live = remoteLive, live.dayKey == DayRows.key(for: now),
           isNewerClaim(live) {
            let handedOver = session.startDate == live.adoptedStart || session.startDate == live.active?.startDate
            if !handedOver {
                let end = min(session.targetEndDate, max(session.startDate, live.claimedAt ?? now))
                recordSession(session: Session(retiming: session, newEnd: end),
                              elapsed: end.timeIntervalSince(session.startDate), via: .switched)
            }
            return
        }
        // Away long enough that resuming would invent overtime: bank the work
        // up to its planned end and start fresh.
        if now > session.targetEndDate.addingTimeInterval(Self.restoreGrace) {
            let planned = Session(retiming: session, newEnd: session.targetEndDate)
            recordSession(session: planned, elapsed: planned.totalDuration, via: .expiredWhileClosed)
            return
        }

        activeSession = session
        if let config = sessionTypeStore.config(for: session.typeId), wantsSitStand(config) {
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
        remoteLive = nil

        // Empty the stores in memory too. Deleting only the files leaves every
        // record still loaded, and the next save writes them all back — which
        // is why the first version of this appeared to do nothing.
        habitStore.clearAll()
        sleepStore.clearAll()
        statsStore.clearAll()
        sessionTypeStore.clearAll()
        dayContextStore.clearAll()
        dayTemplateStore.clearAll()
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
        AppState.refreshSiriPhrases()
        unlockStore.start()

        // On a first run these wait for the end of onboarding: two system
        // permission sheets over a window the user hasn't seen yet explain
        // nothing, and the last step says what they're for.
        guard !isOnboarding else { return }
        requestSystemPermissions()
        presentMorningIfDue()
    }

    /// Asks for the two grants Cadence needs to do its job: the calendar, so a
    /// session can run until the next meeting, and notifications, so it can
    /// say when one is over.
    func requestSystemPermissions() {
        Task { @MainActor in
            await calendarService.requestAccess()
            // Only the phone posts notifications — the sit/stand prompt. The
            // Mac puts its prompts in a panel of its own and asks for nothing.
            #if os(iOS)
            await notificationService.requestPermission()
            #endif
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
        presentMorningIfDue()
    }

    // MARK: - Session Control

    /// Starts a session from the New Session panel. When a session is already
    /// running this acts as a switch: the current session is recorded first.
    func startSession(via source: PilotEvent.StartSource = .newSession, asksAboutOutgoing: Bool = true,
                      startingAt start: Date? = nil) {
        let duration = resolvedDuration()
        guard duration > 0 else { return }
        guard let config = sessionTypeStore.config(for: selectedTypeId) else { return }
        // Started here, the day runs here — the session running elsewhere
        // taken over first, so it's logged as switched out of like any other.
        holdDay()
        // What was being recommended at the moment of choosing, before the
        // choice changes it — so the log says whether it was taken.
        let suggestion = suggestedNextSession()

        // Switching ends the outgoing session as surely as End does, so it
        // gets the same prompt — otherwise sessions you switch away from
        // could never be reflected on.
        if let session = activeSession {
            // Backdated, the outgoing session ends where the new one begins.
            let endedAt = start ?? Date()
            let entry = recordSession(session: session,
                                      elapsed: max(0, endedAt.timeIntervalSince(session.startDate)),
                                      via: .switched)
            _ = sitStandManager.stop()
            timerEngine.stop()
            // Not when the autopilot moves you on: a prompt at every block
            // boundary would be the opposite of help. The day's list still
            // opens it for anything worth writing up.
            if let entry, asksAboutOutgoing { promptForReflection(entry) }
        }
        stopOvertime()

        let begins = start ?? Date()
        let session = Session(typeId: config.id, mode: config.mode, totalDuration: duration,
                              startDate: begins, targetEndDate: begins.addingTimeInterval(duration))
        activeSession = session
        timerEngine.start(until: session.targetEndDate)

        if wantsSitStand(config) {
            sitStandManager.start()
        }

        applyBlockerForSession(typeId: config.id)
        #if os(macOS)
        breakOverlay.hide()
        #endif
        breakInterrupted = false
        updateBreakOverlay()
        updateBreakMusic()
        persistActiveSession()
        idleNudger.noteSessionActivity()
        isIdleNudgeVisible = false
        #if os(iOS)
        // A break on the phone opens on its light, the way the Mac's covers
        // the screen.
        activePanel = isOnNothingBreak ? .activeSession : nil
        #else
        activePanel = nil
        #endif
        updateMenuBarTitle()
        pilotLog.record(.sessionStarted(typeId: config.id, plannedSeconds: Int(duration), via: source,
                                        suggestedTypeId: suggestion?.config.id,
                                        suggestedSeconds: suggestion.map { $0.minutes * 60 }))
        refreshPlan()
    }

    private func applyBlockerForSession(typeId: String) {
        if typeId == nothingBreakTypeId, preferences.breakBlocksWorkSites,
           !websiteBlocker.breakSites.isEmpty {
            websiteBlocker.activateBreak()
        } else if !websiteBlocker.activeSites.isEmpty && websiteBlocker.shouldBlock(typeId: typeId) {
            websiteBlocker.activate()
        } else {
            websiteBlocker.deactivate()
        }
    }

    /// "End" — record the session, ask how it went, and drop back to idle.
    /// With the plan guiding the day, what's next is put to you straight
    /// away — after the write-up, if this type asks for one.
    func endSession() {
        if let session = activeSession,
           let entry = recordSession(session: session, elapsed: session.elapsed, via: .end) {
            promptForReflection(entry)
        }
        cleanupSession()
        syncService.push()
        promptWhatsNext()
    }

    func addFiveMinutes() {
        guard let session = activeSession else { return }
        let newSession = Session(extending: session, additionalSeconds: 5 * 60)
        pilotLog.record(.sessionRetimed(typeId: session.typeId, bySeconds: 5 * 60))
        activeSession = newSession
        isInOvertime = false
        stopOvertime()
        timerEngine.start(until: newSession.targetEndDate)
        persistActiveSession()
        updateMenuBarTitle()
        refreshPlan()
    }

    /// Pull the end time in by five minutes; ends the session if less than a
    /// minute would remain.
    func subtractFiveMinutes() {
        guard let session = activeSession, !isInOvertime else { return }
        let newEnd = session.targetEndDate.addingTimeInterval(-5 * 60)
        guard newEnd.timeIntervalSince(Date()) > 60 else {
            // A break taken down to nothing ends the way its own button
            // ends it, with no write-up to fill in.
            if isOnNothingBreak { endBreakEarly() } else { endSession() }
            return
        }
        let newSession = Session(retiming: session, newEnd: newEnd)
        pilotLog.record(.sessionRetimed(typeId: session.typeId, bySeconds: -5 * 60))
        activeSession = newSession
        timerEngine.start(until: newEnd)
        persistActiveSession()
        updateMenuBarTitle()
        refreshPlan()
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
            recordSession(session: session, elapsed: session.elapsed, via: .menu)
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
    /// slot meetings when the calendar says so, and take turns between the
    /// break types — nothing for anyone to set up first.
    func suggestedNextSession(at now: Date = Date()) -> SessionSuggestion? {
        guard preferences.sessionsEnabled, preferences.suggestionsEnabled else { return nil }
        statsStore.ensureToday()
        let stats = statsStore.today
        let types = sessionTypeStore.orderedTypes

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

        // An event is in progress at, or starts within a few minutes of, the
        // reference point: recommend the session it runs as — a Meeting for a
        // meeting, Focus for a focus hold, Move for a workout — until it ends,
        // rather than a timed block that would overrun it. An event the
        // active session already covers ends at ~reference, so it's excluded via
        // `coveredTolerance` — otherwise back-to-back meetings would re-surface
        // the one just finishing instead of the next one. Appointments and
        // travel have no session type: you're away, so there's nothing to run.
        let coveredTolerance: TimeInterval = 2 * 60
        let imminentWindow: TimeInterval = 5 * 60
        if preferences.suggestionsFollowCalendar,
           let match = calendarService.eventsToday
            .sorted(by: { $0.startDate < $1.startDate })
            .filter({ $0.endDate > reference + coveredTolerance
                && $0.startDate.timeIntervalSince(reference) < imminentWindow })
            .lazy
            .compactMap({ event in self.sessionType(for: event.kind).map { (event: event, config: $0) } })
            .first {
            let seconds = match.event.endDate.timeIntervalSince(reference)
            let fallback = match.event.kind == .meeting ? "Until your meeting ends" : "Until it ends"
            return SessionSuggestion(
                config: match.config,
                minutes: max(1, Int((seconds / 60).rounded())),
                reason: match.event.title.map { "Until “\($0)” ends" } ?? fallback
            )
        }

        // With the day started, the plan says what's next: the block under
        // way at the reference point, for what's left of it.
        if let plan = todayPlan,
           let block = plan.blocks.first(where: { $0.source != .calendar
               && $0.end > reference + coveredTolerance
               && $0.start.timeIntervalSince(reference) < imminentWindow }),
           let typeId = block.typeId, let config = sessionTypeStore.config(for: typeId) {
            let until = block.end.formatted(date: .omitted, time: .shortened)
            let reason: String
            switch block.source {
            case .anchor: reason = "\(block.title), planned until \(until)"
            case .rest: reason = "Planned break until \(until)"
            case .focus, .calendar: reason = "Planned until \(until)"
            }
            let start = max(reference, block.start)
            return SessionSuggestion(config: config,
                                     minutes: max(1, Int((block.end.timeIntervalSince(start) / 60).rounded())),
                                     reason: reason)
        }

        // The session this suggestion follows: the active one, or when idle
        // the most recently finished one today.
        let previousTypeId = activeSession?.typeId
            ?? stats.sessionLog.max(by: { $0.endDate < $1.endDate })?.category
        let afterFocus = previousTypeId
            .flatMap { sessionTypeStore.displayConfig(for: $0)?.mode } == .focus

        // After focus: a break, the one that's had least of today so they
        // take turns — Break, then Move, then Break. Meals are left to the
        // plan and the calendar: Eat at three in the afternoon is no break.
        if afterFocus {
            let meal = mealTypeId
            let breaks = types.filter { $0.mode == .break && $0.id != meal }
            if let pick = breaks.min(by: { stats.minutes(for: $0.id) < stats.minutes(for: $1.id) }) {
                return SessionSuggestion(config: pick, minutes: fitBeforeNextEvent(preferences.breakBlockMinutes),
                                         reason: breakReason(at: now))
            }
        }

        // Otherwise (fresh day, or coming off a break): focus. Meetings come
        // from the calendar, not from here.
        let focusTypes = types.filter { $0.mode == .focus }
        if let pick = focusTypes.first(where: { $0.id == "focus" })
            ?? focusTypes.first(where: { $0.id != "meeting" }) ?? focusTypes.first {
            return SessionSuggestion(config: pick, minutes: fitBeforeNextEvent(preferences.focusBlockMinutes),
                                     reason: nil)
        }
        if let any = types.first {
            return SessionSuggestion(config: any, minutes: fitBeforeNextEvent(15), reason: nil)
        }
        return nil
    }

    /// The session type a calendar event of this kind runs as. Nil for time
    /// away — an appointment, a journey — which there's nothing to run for,
    /// and for a kind whose usual type has been deleted.
    func sessionType(for kind: CalendarEventKind) -> SessionTypeConfig? {
        let types = sessionTypeStore.orderedTypes
        func type(_ id: String) -> SessionTypeConfig? { types.first { $0.id == id } }
        switch kind {
        case .meeting: return type("meeting") ?? types.first { $0.mode == .focus }
        case .focusHold: return type("focus") ?? types.first { $0.mode == .focus && $0.id != "meeting" }
        case .workout: return type("move")
        case .meal: return mealTypeId.flatMap(type)
        case .appointment, .travel, .ignored: return nil
        }
    }

    /// The type meals run as: one you've named for eating — "Eat", "Lunch",
    /// "Food" — when there is one, so a meal on the plan and the session you
    /// actually start for it are the same thing. Otherwise the shipped type
    /// for it: Eat, or Needs on an install from before Eat existed.
    var mealTypeId: String? {
        let types = sessionTypeStore.orderedTypes
        return types.first { Self.isMealName($0.name) }?.id
            ?? types.first { Self.shippedMealTypeIds.contains($0.id) }?.id
    }

    /// The types the shipped plans have put meals on, newest first.
    static let shippedMealTypeIds = ["eat", "needs"]

    static func isMealName(_ name: String) -> Bool {
        let words = EventClassifier.normalized(name)
        return ["eat", "eating", "lunch", "meal", "meals", "food", "breakfast", "dinner"]
            .contains { words.contains(" \($0) ") }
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
        startSession(via: .suggestion)
    }

    // MARK: - The ideal day and its plan

    /// The ideal day for a day type. The home day's end is the end of the
    /// working hours in preferences — the window the idle reminder keeps — so
    /// the two can never disagree.
    func template(for dayType: DayType) -> DayTemplate {
        var template = dayTemplateStore.template(for: dayType)
        if dayType == .home {
            template.endMinute = preferences.workdayEndMinute
        }
        // A meal still on a shipped meal type runs as your meal type, so
        // "Lunch" is satisfied by an Eat session, starts one when you step
        // away, and is what time away is offered as — and a shipped plan's
        // Eat lunch lands on Needs on an install that only has Needs. An
        // anchor you've put on some other type yourself is left as you set it.
        if let meal = mealTypeId {
            for index in template.anchors.indices
            where Self.shippedMealTypeIds.contains(template.anchors[index].typeId)
                && Self.isMealName(template.anchors[index].name) {
                template.anchors[index].typeId = meal
            }
        }
        return template
    }

    func updateTemplate(_ template: DayTemplate) {
        if template.dayType == .home {
            preferences.workdayEndMinute = template.endMinute
        }
        dayTemplateStore.update(template)
        refreshPlan()
    }

    var todayContext: DayContext {
        dayContextStore.context(for: DayRows.key(for: Date()))
    }

    /// When a day finishes: what was said for it on the morning sheet, or its
    /// kind's ideal end.
    func endMinute(of context: DayContext) -> Int {
        context.endMinute ?? template(for: context.resolvedDayType).endMinute
    }

    /// Today has been started, isn't over, and hasn't reached its end — so
    /// it's a working day now, however early it began.
    func isDayUnderWay(at now: Date = Date()) -> Bool {
        let context = dayContextStore.context(for: DayRows.key(for: now))
        guard context.startedAt != nil, context.endedAt == nil else { return false }
        return TimeFormatting.minutesFromMidnight(of: now) < endMinute(of: context)
    }

    /// Sit/stand runs for a type that wants it, on a day that has a standing
    /// desk. The day type decides rather than the machine: a laptop is the
    /// same machine at home and in the office. A phone that doesn't run the
    /// day has no kinds of day, so there the type alone decides.
    private func wantsSitStand(_ config: SessionTypeConfig) -> Bool {
        guard preferences.runsDayHere else { return config.sitStandEnabled }
        return config.sitStandEnabled && template(for: todayContext.resolvedDayType).sitStand
    }

    /// Today's calendar read again, fresh from its accounts, and the plan
    /// remade around it.
    func refreshCalendar() {
        calendarService.refreshFromSources()
        refreshPlan()
    }

    /// What the plan would be for a choice on the morning sheet, before it's
    /// made — finishing at `endMinute` when one's been set for the day.
    func previewPlan(for choice: MorningChoice, endMinute: Int? = nil, now: Date = Date()) -> DayPlan {
        DayPlanner.plan(planInput(for: choice.dayType, different: choice == .different,
                                  endMinute: endMinute, now: now))
    }

    /// Replans the rest of today from scratch. Pure and cheap, so it runs
    /// whenever anything the plan depends on may have moved — a session
    /// starting or ending, the calendar, a setting, and every minute, since
    /// the plan starts from now. Only the device running the day plans; the
    /// others show its plan, from the live day, for as long as it's today's.
    func refreshPlan(now: Date = Date()) {
        defer {
            publishLiveDay(now: now)
            updateReminders(now: now)
        }
        let key = DayRows.key(for: now)
        // Run elsewhere — or, on a phone that doesn't run the day, whatever
        // the Mac last said.
        if let live = dayRunElsewhere(now: now) ?? (preferences.runsDayHere ? nil : remoteLive) {
            let plan = live.dayKey == key && !live.blocks.isEmpty
                ? DayPlan(blocks: live.blocks, notes: []) : nil
            if plan != todayPlan { todayPlan = plan }
            todayPlanDayKey = nil
            planChange = nil
            return
        }
        let context = dayContextStore.context(for: key)
        guard context.startedAt != nil, context.endedAt == nil,
              preferences.pilotLevel != .off else {
            todayPlan = nil
            todayPlanDayKey = nil
            return
        }
        if todayPlanDayKey != key {
            todayPlan = nil
            pinnedAnchors = [:]
            planChange = nil
        }
        let input = planInput(for: context.resolvedDayType, different: context.isUnusual,
                              endMinute: context.endMinute, now: now)
        let plan = DayPlanner.plan(input)
        if let previous = todayPlan, plan != previous,
           let change = DayPlanner.change(from: previous, to: plan, now: now,
                                                busyUntil: input.busyUntil, satisfied: input.satisfied) {
            planChange = change
            pilotLog.record(.planChanged(anchorId: change.anchorId,
                                         fromMinute: TimeFormatting.minutesFromMidnight(of: change.from),
                                         toMinute: change.to.map(TimeFormatting.minutesFromMidnight(of:))))
        }
        if plan != todayPlan { todayPlan = plan }
        todayPlanDayKey = key
    }

    // MARK: - Which device runs the day

    /// Another device holds today, on a claim newer than any this one has
    /// made — its record, to be drawn here. Nil when this device holds it, or
    /// nobody has claimed it yet.
    func dayRunElsewhere(now: Date = Date()) -> LiveDay? {
        guard let live = remoteLive, live.dayKey == DayRows.key(for: now),
              live.released != true, isNewerClaim(live) else { return nil }
        return live
    }

    /// Another device's claim on today, made after any this one has made.
    private func isNewerClaim(_ live: LiveDay) -> Bool {
        guard let theirs = live.claimedAt, live.controllerId != DeviceIdentity.id else { return false }
        if let mine = dayClaim, mine.dayKey == live.dayKey, mine.at >= theirs { return false }
        return true
    }

    /// This device is the one running today: it can, and no other device has
    /// taken it.
    func holdsDay(now: Date = Date()) -> Bool {
        preferences.runsDayHere && dayRunElsewhere(now: now) == nil
    }

    /// The device holding the day, when it isn't this one — "your Mac".
    func dayHolderName(now: Date = Date()) -> String? {
        dayRunElsewhere(now: now)?.deviceKind.name
    }

    /// Whether to offer Take over: this device can run the day, and another
    /// has something of today's to hand over — a session or a plan.
    func canTakeOverDay(now: Date = Date()) -> Bool {
        guard preferences.runsDayHere, let live = dayRunElsewhere(now: now) else { return false }
        return remoteSession(now: now) != nil || !live.blocks.isEmpty
    }

    /// "Take over here": the day moves to this device — the session running
    /// elsewhere, its sit/stand clock where it had got to, and the plan with
    /// the choices made in it so far. The other device lets go when it hears.
    func takeOverDay(now: Date = Date()) {
        guard preferences.runsDayHere else { return }
        let live = dayRunElsewhere(now: now)
        let adopted = live.flatMap { adopt($0, now: now) }
        claimDay(now: now, adopting: adopted)
        // Taking the other device's plan over isn't the plan moving.
        planChange = nil
        if live != nil { pilotLog.record(.dayTakenOver) }
    }

    /// Anything that runs the day — a session started, the day started or
    /// resumed — runs it here, taking it from wherever it was.
    private func holdDay(now: Date = Date()) {
        guard preferences.runsDayHere else { return }
        if dayRunElsewhere(now: now) != nil {
            takeOverDay(now: now)
        } else {
            claimDay(now: now)
        }
    }

    /// Takes over what another device was running today. Returns the start
    /// of the session it took, if it took one.
    private func adopt(_ live: LiveDay, now: Date) -> Date? {
        pinnedAnchors = live.pins ?? [:]
        // So the replan that follows carries the pins rather than starting
        // the day's plan afresh.
        todayPlanDayKey = live.dayKey
        // From a build that kept them only on the live day.
        if let dropped = live.skippedAnchors, !dropped.isEmpty {
            dayContextStore.dropAnchors(dropped, for: live.dayKey)
        }
        pilotPausedUntil = live.pausedUntil
        if let posture = live.posture { sitStandManager.apply(posture) }
        guard activeSession == nil, let session = remoteSession(now: now) else { return nil }
        activeSession = session
        isInOvertime = false
        if let config = sessionTypeStore.config(for: session.typeId), wantsSitStand(config) {
            sitStandManager.start()
        }
        applyBlockerForSession(typeId: session.typeId)
        if now < session.targetEndDate {
            timerEngine.start(until: session.targetEndDate)
        } else {
            beginOvertime()
        }
        updateBreakOverlay()
        updateBreakMusic()
        updateMenuBarTitle()
        return session.startDate
    }

    /// `adopting` the start of a session just taken over; otherwise one
    /// taken over earlier today stays on the claim.
    private func claimDay(now: Date, adopting: Date? = nil) {
        let key = DayRows.key(for: now)
        let earlier = dayClaim?.dayKey == key ? dayClaim?.adoptedStart : nil
        // After the claim it beats, whatever this device's clock says: a
        // phone running a minute behind the Mac must still win the Take
        // over it just made.
        let after = remoteLive.flatMap { $0.dayKey == key ? $0.claimedAt : nil }
        let at = max(now, after.map { $0.addingTimeInterval(1) } ?? now)
        dayClaim = DayClaim(dayKey: key, at: at, adoptedStart: adopting ?? earlier)
        // What the other device said is history once this one holds the day.
        remoteLive = nil
        if !SyncService.isRunningTests {
            UserDefaults.standard.removeObject(forKey: Self.remoteLiveKey)
            UserDefaults.standard.set(try? JSONEncoder().encode(dayClaim), forKey: Self.dayClaimKey)
        }
        persistActiveSession()
        refreshPlan(now: now)
    }

    /// Another device took the day. Whatever ran here stops: the session it
    /// took over goes unlogged — it's that device's to log now — and one it
    /// didn't take is logged up to the moment it took the day. The prompts
    /// go with it.
    private func letGoOfDay(to live: LiveDay, now: Date = Date()) {
        dayClaim = nil
        if !SyncService.isRunningTests {
            UserDefaults.standard.removeObject(forKey: Self.dayClaimKey)
        }
        if let data = try? LiveDay.encoder.encode(live) { syncService.adoptLive(data) }
        pilotOffer = nil
        planChange = nil
        awayReturn = nil
        posturePrompt = nil
        if let session = activeSession {
            let handedOver = session.startDate == live.adoptedStart || session.startDate == live.active?.startDate
            if !handedOver {
                let end = min(now, max(session.startDate, live.claimedAt ?? now))
                recordSession(session: session, elapsed: end.timeIntervalSince(session.startDate), via: .switched)
                syncService.push()
            }
            cleanupSession()
        }
        if activePanel == .morning { activePanel = nil }
        pilotLog.record(.dayHandedOver(to: live.deviceKind.rawValue))
    }

    /// Hands the day back when this device stops running days — the phone's
    /// switch turned off — so the Mac takes it up again without being asked.
    func releaseDay(now: Date = Date()) {
        guard let claim = dayClaim, claim.dayKey == DayRows.key(for: now) else { return }
        dayClaim = nil
        if !SyncService.isRunningTests {
            UserDefaults.standard.removeObject(forKey: Self.dayClaimKey)
        }
        // Still a claim, carrying the session taken over with it: a device
        // that never heard of the takeover lets go of that session here
        // rather than logging it alongside this one.
        syncService.publishLive(LiveDay(dayKey: claim.dayKey, blocks: [], active: nil,
                                        controllerId: DeviceIdentity.id,
                                        controllerKind: .current,
                                        claimedAt: max(Date(), claim.at),
                                        adoptedStart: claim.adoptedStart, released: true))
        refreshPlan(now: now)
    }

    /// Publishes this device's day for the others, while it holds it.
    /// Called wherever the plan or the running session may have changed;
    /// `SyncService.publishLive` drops a day that hasn't.
    private func publishLiveDay(now: Date = Date()) {
        let key = DayRows.key(for: now)
        guard holdsDay(now: now),
              dayClaim?.dayKey == key || activeSession != nil || todayPlan != nil else { return }
        syncService.publishLive(LiveDay(
            dayKey: key,
            blocks: todayPlan?.blocks ?? [],
            active: activeSession,
            controllerId: DeviceIdentity.id,
            controllerKind: .current,
            claimedAt: dayClaim?.dayKey == key ? dayClaim?.at : nil,
            adoptedStart: dayClaim?.dayKey == key ? dayClaim?.adoptedStart : nil,
            posture: sitStandManager.snapshot,
            pins: pinnedAnchors.isEmpty ? nil : pinnedAnchors,
            skippedAnchors: { let dropped = dayContextStore.context(for: key).droppedAnchors
                              return dropped.isEmpty ? nil : dropped }(),
            pausedUntil: pilotPausedUntil.flatMap { $0 > now ? $0 : nil }))
    }

    /// Another device's day, arriving. If it has taken the day from this one,
    /// this one lets go.
    func receiveLiveDay(_ data: Data) {
        guard let live = try? JSONDecoder().decode(LiveDay.self, from: data),
              // This device's own record, back from the server: nothing new.
              live.controllerId != DeviceIdentity.id,
              live != remoteLive else { return }
        let now = Date()
        let held = holdsDay(now: now) && (dayClaim?.dayKey == DayRows.key(for: now) || activeSession != nil)
        remoteLive = live
        if !SyncService.isRunningTests {
            UserDefaults.standard.set(data, forKey: Self.remoteLiveKey)
        }
        if held {
            if live.dayKey == DayRows.key(for: now), isNewerClaim(live) {
                letGoOfDay(to: live, now: now)
            } else {
                // An older record, written before its device saw this one's
                // claim: put this device's back over it.
                syncService.republishLive()
            }
        }
        refreshPlan()
    }

    /// The session running elsewhere, as this device shows it: today's, not
    /// long abandoned in overtime, on the device that holds the day, and only
    /// while this one isn't running one of its own — which, being here, is
    /// the one that matters.
    func remoteSession(now: Date = Date()) -> Session? {
        guard activeSession == nil, let live = remoteLive,
              live.dayKey == DayRows.key(for: now), let session = live.active,
              session.startDate <= now,
              now.timeIntervalSince(session.targetEndDate) < Self.remoteOvertimeLimit else { return nil }
        // A record that claims the day only counts while its claim stands.
        if live.claimedAt != nil, dayRunElsewhere(now: now) == nil { return nil }
        return session
    }

    /// The session running now, here or elsewhere.
    func liveSession(now: Date = Date()) -> Session? {
        activeSession ?? remoteSession(now: now)
    }

    /// The plan's blocks still to come, as the Today page lists them — less
    /// an event the running session is already attending, whose own row
    /// says it. Listed as well, the meeting showed twice: once as booked, once
    /// as running.
    func upcomingPlan(now: Date = Date()) -> [PlannedBlock] {
        (todayPlan?.blocks ?? []).filter { block in
            guard block.end > now else { return false }
            if block.source == .calendar, let session = liveSession(now: now), block.typeId == session.typeId,
               block.start < session.targetEndDate, block.end > session.startDate {
                return false
            }
            return true
        }
    }

    /// Puts a moved anchor back where it was, and holds it there for the day.
    func undoPlanChange() {
        guard let change = planChange else { return }
        pinnedAnchors[change.anchorId] = change.from
        planChange = nil
        pilotLog.record(.planChangeUndone(anchorId: change.anchorId))
        refreshPlan()
    }

    func dismissPlanChange() {
        planChange = nil
    }

    private func planInput(for dayType: DayType, different: Bool, endMinute: Int?,
                           now: Date) -> DayPlanner.Input {
        var template = template(for: dayType)
        if let endMinute { template.endMinute = endMinute }
        let types = sessionTypeStore.orderedTypes
        let focusTypeId = sessionType(for: .focusHold)?.id ?? "focus"
        // What your days have shown, where you haven't said to keep your own.
        let learned = preferences.learnsFromDays && !different ? learning(for: dayType, now: now) : nil
        template.anchors = template.anchors.map { anchor in
            guard case .at = anchor.timing, let finding = learned?.anchorMinutes[anchor.id],
                  !isKept(Self.anchorKey(dayType, anchor.id), finding.value) else { return anchor }
            var adjusted = anchor
            adjusted.timing = .at(minute: finding.value)
            return adjusted
        }
        let learnedFocus = learned?.focusMinutes.flatMap {
            isKept(Self.focusKey(dayType), nil) ? nil : $0.value
        }
        // A different day follows the calendar and nothing else; and an
        // anchor whose session type has been deleted has nothing to run.
        let key = DayRows.key(for: now)
        let dropped = Set(dayContextStore.context(for: key).droppedAnchors)
        template.anchors = different ? [] : template.anchors.filter {
            sessionTypeStore.config(for: $0.typeId) != nil && !dropped.contains($0.id)
        }

        let booked = calendarService.eventsToday.map { event in
            DayPlanner.Event(id: event.event.eventIdentifier ?? "\(event.startDate.timeIntervalSince1970)",
                             title: event.title ?? "Event", start: event.startDate, end: event.endDate,
                             kind: event.kind, typeId: sessionType(for: event.kind)?.id)
        }
        // A meeting ended early gives its time back, so there's something
        // to do next straight away.
        let events = DayPlanner.attended(booked, log: statsStore.today.sessionLog,
                                         runningTypeId: activeSession?.typeId)

        var satisfied: [String: Date] = [:]
        func satisfy(_ typeId: String, until end: Date) {
            satisfied[typeId] = max(satisfied[typeId] ?? .distantPast, end)
        }
        // A workout or a lunch on the calendar is that anchor, already placed.
        for event in events where event.kind == .workout || event.kind == .meal {
            if let typeId = event.typeId { satisfy(typeId, until: event.end) }
        }
        // One already done today counts, if it ran long enough to be the real
        // thing rather than a short break of the same type. Never the focus
        // type: focus is what everything else is filled with.
        for anchor in template.anchors where anchor.typeId != focusTypeId {
            for entry in statsStore.today.sessionLog
            where !entry.isNote && entry.category == anchor.typeId
                && entry.durationSeconds >= Double(anchor.minMinutes) * 60 {
                satisfy(anchor.typeId, until: entry.endDate)
            }
        }
        var busyUntil: Date?
        var precedingFocusUntil: Date?
        if let session = activeSession {
            // Only while it's inside its planned time: a session running over
            // has had its turn, and the plan takes the time back from now.
            if session.targetEndDate > now { busyUntil = session.targetEndDate }
            if session.typeId != focusTypeId,
               template.anchors.contains(where: { $0.typeId == session.typeId }) {
                satisfy(session.typeId, until: session.targetEndDate)
            }
            if session.typeId == focusTypeId { precedingFocusUntil = max(now, session.targetEndDate) }
        } else if let last = statsStore.today.sessionLog.filter({ !$0.isNote }).max(by: { $0.endDate < $1.endDate }),
                  last.category == focusTypeId, now.timeIntervalSince(last.endDate) < 5 * 60 {
            precedingFocusUntil = now
        }

        return DayPlanner.Input(
            template: template, day: now, now: now, events: events,
            satisfied: satisfied, busyUntil: busyUntil,
            precedingFocusUntil: precedingFocusUntil,
            focusTypeId: focusTypeId,
            breakTypeId: types.first { $0.id == "break" }?.id ?? types.first { $0.mode == .break }?.id,
            focusMinutes: learnedFocus ?? preferences.focusBlockMinutes,
            breakMinutes: preferences.breakBlockMinutes,
            previous: todayPlan,
            fillsGaps: !different,
            pins: pinnedAnchors,
            notBefore: deferredAnchors?.dayKey == key ? deferredAnchors?.notBefore ?? [:] : [:])
    }

    // MARK: - Learning

    /// What this kind of day has shown so far.
    func learning(for dayType: DayType, now: Date = Date()) -> Learning {
        if let cached = learningCache[dayType], now.timeIntervalSince(cached.at) < 10 * 60,
           Calendar.current.isDate(cached.at, inSameDayAs: now) {
            return cached.learning
        }
        let learning = Learner.learn(Learner.Input(
            dayType: dayType, template: template(for: dayType),
            events: pilotLog.events(), contexts: dayContextStore.contexts,
            days: statsStore.allDays,
            focusTypeId: sessionType(for: .focusHold)?.id ?? "focus",
            breakTypeId: nothingBreakTypeId,
            currentFocusMinutes: preferences.focusBlockMinutes,
            currentBreakMinutes: preferences.breakBlockMinutes,
            currentSitMinutes: preferences.sitMinutes,
            today: now))
        learningCache[dayType] = (now, learning)
        return learning
    }

    static func anchorKey(_ dayType: DayType, _ anchorId: String) -> String { "\(dayType.rawValue).anchor.\(anchorId)" }
    static func focusKey(_ dayType: DayType) -> String { "\(dayType.rawValue).focus" }

    /// You said to keep your own over this — for anchors, over this learned
    /// value (a different one later is news again); for focus, altogether.
    func isKept(_ key: String, _ value: Int?) -> Bool {
        guard let kept = learningChoices.kept[key] else { return false }
        guard let value else { return true }
        return abs(kept - value) < 10
    }

    func keepMine(_ key: String, over value: Int) {
        learningChoices.kept[key] = value
        saveLearningChoices()
    }

    func stopKeeping(_ key: String) {
        learningChoices.kept[key] = nil
        saveLearningChoices()
    }

    /// Suggestions already acted on or waved away stay out of sight for two
    /// weeks, so the evidence behind them has time to change.
    func isHidden(_ key: String, now: Date = Date()) -> Bool {
        learningChoices.hiddenUntil[key].map { now < $0 } ?? false
    }

    func hideSuggestion(_ key: String) {
        learningChoices.hiddenUntil[key] = Date().addingTimeInterval(14 * 24 * 60 * 60)
        saveLearningChoices()
    }

    private func saveLearningChoices() {
        if !SyncService.isRunningTests,
           let data = try? JSONEncoder().encode(learningChoices) {
            UserDefaults.standard.set(data, forKey: "cadence.learningChoices")
        }
        refreshPlan()
    }

    // MARK: - Noticing an odd day

    /// Yesterday, if it was started as a normal day but went well off the
    /// usual path — hardly any focus for the hours it had, or the autopilot
    /// waved off again and again — and hasn't been asked about. You often only
    /// know a day was unusual once it's over; this asks so you don't have to
    /// remember to say.
    func oddYesterday(now: Date = Date()) -> String? {
        guard let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now) else { return nil }
        let key = DayRows.key(for: yesterday)
        guard let context = dayContextStore.contexts[key], context.startedAt != nil, !context.isUnusual,
              !isHidden("unusual.\(key)", now: now) else { return nil }
        // From when it was really started to when it was meant to finish.
        let started = context.startedAt.map(TimeFormatting.minutesFromMidnight(of:)) ?? 0
        let hours = max(60, endMinute(of: context) - started)
        let focus = statsStore.allDays.first { $0.date == key }?
            .minutes(for: sessionType(for: .focusHold)?.id ?? "focus") ?? 0
        let wavedOff = pilotLog.events().filter { event in
            guard DayRows.key(for: event.at) == key else { return false }
            switch event.kind {
            case .pilotSkipped, .pilotPaused: return true
            default: return false
            }
        }.count
        return focus * 4 < hours || wavedOff >= 3 ? key : nil
    }

    /// The answer to `oddYesterday`: leave it out of learning, or not — either
    /// way, not asked again.
    func answerOddDay(_ dateKey: String, leaveOut: Bool) {
        if leaveOut { dayContextStore.setUnusual(true, for: dateKey) }
        learningCache = [:]
        hideSuggestion("unusual.\(dateKey)")
    }

    // MARK: - Words

    /// The last seven days, counted.
    func weekDigest(now: Date = Date()) -> WeekDigest {
        let today = statsStore.today
        let days = (statsStore.allDays.filter { $0.date != today.date } + [today]).map(sessionTypeStore.shown)
        return WeekDigest.make(days: days, contexts: dayContextStore.contexts, events: pilotLog.events(),
                               focusTypeId: sessionType(for: .focusHold)?.id ?? "focus",
                               breakTypeId: nothingBreakTypeId,
                               workoutTypeId: sessionType(for: .workout)?.id, today: now)
    }

    // MARK: - Morning

    /// The morning sheet's three answers. "Different" is a day off the usual
    /// path: planned around the calendar only, and left out of learning.
    enum MorningChoice: String, CaseIterable, Identifiable {
        case home, office, different

        var id: String { rawValue }

        var label: String {
            switch self {
            case .home: "Home day"
            case .office: "Office day"
            case .different: "Different day"
            }
        }

        var dayType: DayType { self == .office ? .office : .home }

        init(_ dayType: DayType) {
            self = dayType == .office ? .office : .home
        }
    }

    /// What today probably is, and why.
    func dayTypeGuess(now: Date = Date()) -> DayTypeInference.Guess {
        let meetings = calendarService.eventsToday.filter { $0.kind == .meeting }
        return DayTypeInference.guess(
            allDayTitles: calendarService.allDayEventsToday.compactMap(\.title),
            meetings: meetings.count,
            meetingsWithRoom: meetings.filter(\.hasRoom).count,
            history: dayContextStore.startedDays(),
            planned: plannedDayTypes(on: now),
            today: now)
    }

    /// The kinds of day whose ideal day is planned on `date`'s weekday.
    /// Empty on a day you've left out of both: no morning, no plan.
    func plannedDayTypes(on date: Date) -> [DayType] {
        DayType.allCases.filter { template(for: $0).isPlanned(on: date) }
    }

    /// The morning hasn't been answered, and it's a working day that isn't
    /// over.
    func isMorningDue(at now: Date = Date()) -> Bool {
        guard !isOnboarding, activeSession == nil, preferences.pilotLevel != .off,
              !dayContextStore.context(for: DayRows.key(for: now)).isMorningHandled else { return false }
        if let until = morningDeferredUntil, now < until { return false }
        if plannedDayTypes(on: now).isEmpty { return false }
        let minute = TimeFormatting.minutesFromMidnight(of: now)
        let latestEnd = DayType.allCases.map { template(for: $0).endMinute }.max() ?? 24 * 60
        return minute >= DayStartDetector.earliestHour * 60 && minute < latestEnd
    }

    /// Puts the morning sheet up when it's due — the app's first page of the
    /// day. Asked on launch, on coming to the front, and when the Mac notices
    /// you've sat down.
    func presentMorningIfDue(now: Date = Date()) {
        guard activePanel == nil, pendingReflection == nil, isMorningDue(at: now),
              dayRunElsewhere(now: now) == nil else { return }
        activePanel = .morning
        bringWindowToFront?()
        pilotLog.record(.morningShown)
    }

    /// Opens the sheet on demand — to look at the plan, or change the day.
    func openMorningSheet() {
        activePanel = .morning
    }

    /// "Start my day": the day becomes what was chosen, finishing at
    /// `endMinute` — nil for the ideal day's end — the plan is made from now,
    /// and its first block starts if it's due.
    func startDay(as choice: MorningChoice, endMinute: Int? = nil, now: Date = Date()) {
        holdDay(now: now)
        let guess = dayTypeGuess(now: now)
        dayContextStore.markStarted(choice.dayType, isUnusual: choice == .different,
                                    endMinute: endMinute, at: now, for: DayRows.key(for: now))
        // A new kind of day is a new plan, not a replan of the old one.
        todayPlan = nil
        pinnedAnchors = [:]
        planChange = nil
        pilotLog.record(.morningAnswered(guessed: guess.dayType.rawValue, answer: choice.rawValue))
        activePanel = nil
        refreshPlan(now: now)
        startPlannedBlockIfDue(now: now)
    }

    /// "Not today": no plan, and no asking again until tomorrow.
    func skipMorning(now: Date = Date()) {
        dayContextStore.markMorningSkipped(for: DayRows.key(for: now))
        pilotLog.record(.morningAnswered(guessed: dayTypeGuess(now: now).dayType.rawValue,
                                         answer: "skipped"))
        activePanel = nil
    }

    /// Closed without an answer: ask again in a while.
    func deferMorning(now: Date = Date()) {
        morningDeferredUntil = now.addingTimeInterval(30 * 60)
        activePanel = nil
    }

    private func startPlannedBlockIfDue(now: Date) {
        guard activeSession == nil, let block = todayPlan?.block(at: now),
              block.source != .calendar, block.start <= now.addingTimeInterval(5 * 60),
              let typeId = block.typeId, sessionTypeStore.config(for: typeId) != nil else { return }
        let minutes = Int((block.end.timeIntervalSince(now) / 60).rounded())
        guard minutes >= 5 else { return }
        selectedTypeId = typeId
        selectPreset(minutes)
        startSession(via: .plan)
    }

    // MARK: - Autopilot

    /// The plan is guiding the day here: this device holds it, prompts on,
    /// a started day, and not paused.
    var isPiloting: Bool {
        preferences.pilotLevel.prompts && todayPlan != nil && !isPilotPaused() && holdsDay()
    }

    /// The bar's "Recommend next" and the plan's prompts say the same thing;
    /// only one of them speaks. While the plan is prompting, it's the prompt.
    var showsSuggestions: Bool { !isPiloting }

    func isPilotPaused(at now: Date = Date()) -> Bool {
        pilotPausedUntil.map { now < $0 } ?? false
    }

    /// One look at the day, every few seconds: is someone away, and is it
    /// nearly time for something else? If so, say so — and leave the doing
    /// to you. The Mac knows when you're away; the phone only ticks while
    /// it's in front, which is someone looking at it.
    func pilotTick(now: Date = Date(), secondsSinceInput: TimeInterval) {
        guard holdsDay(now: now) else {
            if pilotOffer != nil { pilotOffer = nil }
            return
        }
        #if os(macOS)
        noteAway(now: now, secondsSinceInput: secondsSinceInput)
        noteBreakInput(now: now, secondsSinceInput: secondsSinceInput)
        #endif
        guard preferences.pilotLevel.prompts, let plan = todayPlan,
              !isPilotPaused(at: now) else {
            if pilotOffer != nil { pilotOffer = nil }
            return
        }
        let dayEnd = TimeOfDay.date(fromMinuteOfDay: endMinute(of: todayContext), on: now)
        // Asked as if you're here: a prompt already up shouldn't vanish
        // because you stepped away for a minute — it'll be there when you're
        // back. Presence only decides whether a new one is raised.
        let decision = Autopilot.decide(Autopilot.Situation(
            now: now, plan: plan, sessionTypeId: activeSession?.typeId,
            sessionEnd: activeSession?.targetEndDate,
            userPresent: true, dayEnd: dayEnd))

        // A prompt already up stays until it's answered — or until it no
        // longer stands: a session switched by hand, a meeting moved.
        if let offer = pilotOffer {
            // "Your day is done" stands whatever's running: it's about the
            // day, not the session.
            let isDayEnd = offer.block.id == Self.dayEndId && now >= dayEnd
            if !isDayEnd, !Self.sameIntent(offer.action, decision) { pilotOffer = nil }
            return
        }
        if let quiet = pilotQuietUntil, now < quiet { return }
        // Nobody to tell: raise it when they're back.
        guard secondsSinceInput < 120 else { return }
        // Not over an open panel or an unanswered question.
        guard activePanel == nil, pendingReflection == nil else { return }

        // Past the planned end of the day: offer to end it, whatever else
        // the plan would say.
        if now >= dayEnd {
            pilotOffer = PilotOffer(action: .end, block: Self.dayEndBlock(at: dayEnd), dueAt: dayEnd)
            pilotLog.record(.pilotOffered(typeId: ""))
            return
        }

        switch decision {
        case .none:
            return
        case .end:
            let leaving = plan.blocks.first {
                $0.eventKind?.isAway == true
                    && $0.start.addingTimeInterval(-DayPlanner.travelBuffer) <= now && $0.end > now
            }
            let block = leaving ?? Self.dayEndBlock(at: dayEnd)
            pilotOffer = PilotOffer(action: .end, block: block, dueAt: now)
            pilotLog.record(.pilotOffered(typeId: ""))
        case .start(let block), .switchTo(let block):
            guard let typeId = block.typeId, sessionTypeStore.config(for: typeId) != nil else { return }
            // Counting down to when it's time: a calendar event's start, your
            // session's own time being up, or — with nothing running — the
            // block's start. Already past, the prompt says it's time.
            let dueAt: Date
            if block.source == .calendar {
                dueAt = block.start
            } else {
                dueAt = activeSession?.targetEndDate ?? block.start
            }
            pilotOffer = PilotOffer(action: decision, block: block, dueAt: dueAt)
            pilotLog.record(.pilotOffered(typeId: typeId))
        }
    }

    /// Something you leave the desk for: a workout or lunch, from the plan or
    /// the calendar — any block that isn't focus and isn't the short break
    /// between focus blocks. Its prompt says it's due rather than counting
    /// you into it.
    func isDeparture(_ block: PlannedBlock) -> Bool {
        guard block.source != .rest, let typeId = block.typeId,
              let config = sessionTypeStore.config(for: typeId) else { return false }
        return config.mode == .break
    }

    /// What a prompt says at a given moment: counting down to its time, then
    /// what it's time for, and what the button does.
    func promptText(for offer: PilotOffer, at date: Date) -> (title: String, detail: String, action: String) {
        let left = Int(offer.dueAt.timeIntervalSince(date).rounded(.up))
        let countdown = left > 0 ? "\(left / 60):\(String(format: "%02d", left % 60))" : nil
        let running = activeSession.flatMap { sessionTypeStore.displayConfig(for: $0.typeId) }
        switch offer.action {
        case .none:
            return ("", "", "")
        case .end:
            if offer.block.id == Self.dayEndId {
                let detail = running.map { "\($0.name) keeps going until you end the day." }
                    ?? "Wrap up whenever you’re ready."
                return ("Your day is done", detail, "End my day")
            }
            let detail = running.map { "\($0.name) keeps going until you end it." } ?? ""
            return ("Time to leave for “\(offer.block.title)”", detail, "End session")
        case .start(let block), .switchTo(let block):
            let name = block.title
            let title: String
            if isDeparture(block) {
                title = countdown.map { "\(name) in \($0)" } ?? "\(name) is due"
            } else if block.source == .rest {
                title = countdown.map { "Break in \($0)" } ?? "Time for a break"
            } else if block.source == .calendar {
                title = countdown.map { "\(name) in \($0)" } ?? "\(name) is starting"
            } else {
                title = countdown.map { "\(name) in \($0)" } ?? "Time for \(name.lowercased())"
            }
            let until = TimeFormatting.compactClock(of: block.end)
            let detail: String
            if let running {
                detail = "\(running.name) keeps going until you switch."
            } else if isDeparture(block) {
                detail = "Go when you’re ready."
            } else {
                detail = "\(name) until \(until), as planned."
            }
            return (title, detail, running == nil ? "Start" : "Switch now")
        }
    }

    private static func sameIntent(_ a: Autopilot.Action, _ b: Autopilot.Action) -> Bool {
        switch (a, b) {
        case (.start(let x), .start(let y)), (.switchTo(let x), .switchTo(let y)): x.typeId == y.typeId
        case (.end, .end): true
        default: false
        }
    }

    /// The prompt's button: switch, start, or end — your call, made.
    func acceptPilotOffer() {
        guard let offer = pilotOffer else { return }
        pilotOffer = nil
        let now = Date()
        switch offer.action {
        case .none:
            return
        case .start(let block), .switchTo(let block):
            guard let typeId = block.typeId, sessionTypeStore.config(for: typeId) != nil else { return }
            selectedTypeId = typeId
            selectPreset(max(5, Int((block.end.timeIntervalSince(now) / 60).rounded())))
            startSession(via: .autopilot, asksAboutOutgoing: false)
        case .end:
            if offer.block.id == Self.dayEndId {
                endDay(now: now)
                return
            }
            guard let session = activeSession else { return }
            recordSession(session: session, elapsed: session.elapsed, via: .autopilot)
            cleanupSession()
            syncService.push()
        }
    }

    // MARK: - Ending the day

    static let dayEndId = "day-end"

    private static func dayEndBlock(at dayEnd: Date) -> PlannedBlock {
        PlannedBlock(id: dayEndId, start: dayEnd, end: dayEnd, typeId: nil,
                     title: "Your day", source: .calendar)
    }

    var isDayEnded: Bool { todayContext.endedAt != nil }

    /// "End my day": whatever's running is logged and stopped, the rest of
    /// the plan goes, and Cadence is quiet until tomorrow — then the wrap-up.
    /// What didn't happen just didn't happen; nothing is marked as missed.
    func endDay(now: Date = Date()) {
        holdDay(now: now)
        if let session = activeSession {
            recordSession(session: session, elapsed: session.elapsed, via: .end)
            cleanupSession()
            syncService.push()
        }
        pilotOffer = nil
        posturePrompt = nil
        awayReturn = nil
        isIdleNudgeVisible = false
        dayContextStore.markEnded(now, for: DayRows.key(for: now))
        let plannedEnd = TimeOfDay.date(fromMinuteOfDay: endMinute(of: todayContext), on: now)
        pilotLog.record(.dayEnded(minutesEarly: Int(plannedEnd.timeIntervalSince(now) / 60)))
        refreshPlan(now: now)
        activePanel = .wrapUp
        bringWindowToFront?()
    }

    /// Back on: the plan picks up from now, and prompts come back.
    func resumeDay(now: Date = Date()) {
        holdDay(now: now)
        dayContextStore.markEnded(nil, for: DayRows.key(for: now))
        pilotQuietUntil = nil
        pilotLog.record(.dayResumed)
        if activePanel == .wrapUp { activePanel = nil }
        refreshPlan(now: now)
    }

    /// Where today's planner stands. An ended day reads as ended wherever it
    /// was ended, since the day's record is shared; otherwise another
    /// device's claim on today says it's running there.
    func dayPlannerStatus(now: Date = Date()) -> DayPlannerStatus {
        let context = dayContextStore.context(for: DayRows.key(for: now))
        if let ended = context.endedAt { return .ended(at: ended) }
        if let live = dayRunElsewhere(now: now) { return .elsewhere(device: live.deviceKind.name) }
        guard context.startedAt != nil, preferences.plansDay else { return .notStarted }
        if let until = pilotPausedUntil, now < until { return .paused(until: until) }
        return .running(untilMinute: endMinute(of: context))
    }

    /// Whether starting the planner here also has to switch it on: a phone
    /// that doesn't run the day, or a planner set to Off.
    var startingPlannerTurnsItOn: Bool {
        !preferences.runsDayHere || preferences.autopilotLevel == .off
    }

    /// The Day Planner's Start — or Update, or Resume on an ended day. Asked
    /// for here, the planner runs here: a phone that wasn't running the day
    /// starts to, and a planner set to Off comes back on at its default.
    func startDayPlanner(as choice: MorningChoice, endMinute: Int? = nil, now: Date = Date()) {
        guard preferences.sessionsEnabled else { return }
        if !preferences.runsDayHere { preferences.runsDayHere = true }
        if preferences.autopilotLevel == .off {
            preferences.autopilotLevel = PreferencesStore.Default.autopilotLevel
        }
        if isDayEnded {
            dayContextStore.markEnded(nil, for: DayRows.key(for: now))
            pilotQuietUntil = nil
            pilotLog.record(.dayResumed)
        }
        startDay(as: choice, endMinute: endMinute, now: now)
    }

    // MARK: - Quick sessions

    /// The types the + menu offers to start in one tap, in this order —
    /// those still around; a type added later goes through New Session.
    static let quickSessionTypeIds = ["focus", "break", "eat", "move"]

    /// Fixed lengths for the quick types that don't take theirs from the
    /// ideal day: a short break, and a proper walk or workout.
    static let quickSessionMinutes = ["break": 10, "move": 45]

    var quickSessionTypes: [SessionTypeConfig] {
        Self.quickSessionTypeIds.compactMap { sessionTypeStore.config(for: $0) }
    }

    /// A type's usual length: the focus block for focus types, the meal's
    /// length on today's ideal day for the meal type, the quick menu's own
    /// length for Break and Move, and the break block for any other break.
    func defaultMinutes(for config: SessionTypeConfig) -> Int {
        if config.mode == .focus { return preferences.focusBlockMinutes }
        if let minutes = Self.quickSessionMinutes[config.id] { return minutes }
        if config.id == mealTypeId,
           let meal = template(for: todayContext.resolvedDayType).anchors
               .first(where: { $0.typeId == config.id }) {
            return meal.minutes
        }
        return preferences.breakBlockMinutes
    }

    /// One tap in the + menu: this type, at its usual length — switching
    /// from whatever's running, as the New Session panel would.
    func startQuickSession(_ config: SessionTypeConfig) {
        selectedTypeId = config.id
        selectPreset(defaultMinutes(for: config))
        startSession()
    }

    /// Today in a few facts, for the wrap-up: each type's time, longest first.
    func todaysTotals() -> [(config: SessionTypeConfig, minutes: Int)] {
        let stats = statsStore.today
        return sessionTypeStore.orderedTypes
            .map { ($0, stats.minutes(for: $0.id)) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
    }

    /// The wrap-up's "How was today?", filed as an entry at the day's end.
    func saveDayNote(_ text: String, now: Date = Date()) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        statsStore.recordNote(SessionReflection(notes: trimmed), at: now)
        syncService.push()
    }

    /// The let-it-go button: at the day's end it's carrying on, not skipping.
    func skipLabel(for offer: PilotOffer) -> String {
        offer.block.id == Self.dayEndId ? "Keep going" : "Skip"
    }

    /// Whether the prompt also offers "Not today": only for the ideal day's
    /// anchors, the things the plan keeps finding room for.
    func offersNotToday(for offer: PilotOffer) -> Bool {
        offer.block.source == .anchor && offer.block.id != Self.dayEndId
    }

    /// "Not today": the anchor comes out of today's plan and stays out —
    /// across a relaunch and on the other device — until tomorrow.
    func dropPilotOffer(now: Date = Date()) {
        guard let offer = pilotOffer, offersNotToday(for: offer) else { return }
        pilotOffer = nil
        offer.block.anchorId.map { dropAnchor($0, now: now) }
        pilotLog.record(.pilotSkipped(typeId: offer.block.typeId ?? "", snoozed: false))
    }

    /// Skip on an anchor: tried again from an hour on.
    func deferAnchor(_ anchorId: String, now: Date = Date()) {
        let today = DayRows.key(for: now)
        var notBefore = deferredAnchors?.dayKey == today ? deferredAnchors?.notBefore ?? [:] : [:]
        notBefore[anchorId] = now.addingTimeInterval(Self.anchorSkipDelay)
        deferredAnchors = (today, notBefore)
        // An anchor held in place by Undo would otherwise stay put.
        pinnedAnchors[anchorId] = nil
        refreshPlan(now: now)
    }

    func dropAnchor(_ anchorId: String, now: Date = Date()) {
        dayContextStore.dropAnchors([anchorId], for: DayRows.key(for: now))
        refreshPlan(now: now)
    }

    /// "+10m" asks again in ten minutes. "Skip" lets this one go for now: a
    /// planned anchor moves an hour later — the plan keeps trying to fit it
    /// in — and anything else is left alone until it's over.
    func skipPilotOffer(snooze: Bool, now: Date = Date()) {
        guard let offer = pilotOffer else { return }
        pilotOffer = nil
        if snooze {
            pilotQuietUntil = now.addingTimeInterval(10 * 60)
        } else if offer.block.id == Self.dayEndId {
            // "Keep going": not asked again today.
            pilotQuietUntil = Calendar.current.date(byAdding: .day, value: 1,
                                                   to: Calendar.current.startOfDay(for: now))
        } else if offer.block.source == .anchor {
            offer.block.anchorId.map { deferAnchor($0, now: now) }
        } else {
            pilotQuietUntil = max(offer.block.end, now.addingTimeInterval(60))
        }
        pilotLog.record(.pilotSkipped(typeId: offer.block.typeId ?? "", snoozed: snooze))
        updateReminders()
    }

    // MARK: - Interruptions

    /// The one thing that needs you now, if anything — most pressing first.
    /// One at a time: a stand-up prompt waits behind what's next.
    enum Interruption: Equatable {
        case offer(PilotOffer)
        case away(AwaySpan)
        case posture(PosturePhase)

        /// Stays the same while it's the same question, however its countdown
        /// ticks.
        var key: String {
            switch self {
            case .offer(let offer): "offer-\(offer.block.id)"
            case .away(let away): "away-\(away.from.timeIntervalSince1970)"
            case .posture(let phase): "posture-\(phase.rawValue)"
            }
        }
    }

    var interruption: Interruption? {
        if let pilotOffer { return .offer(pilotOffer) }
        if let awayReturn { return .away(awayReturn) }
        if let posturePrompt { return .posture(posturePrompt) }
        return nil
    }

    /// Puts the interruption in front of whatever you're working in, with a
    /// sound when it's something new.
    private func updatePromptPanel() {
        #if os(macOS)
        guard !SyncService.isRunningTests else { return }
        let current = interruption
        if let key = current?.key, key != shownInterruptionKey {
            notificationService.playPromptSound()
        }
        shownInterruptionKey = current?.key
        promptPanel.update(isNeeded: current != nil, state: self)
        #endif
    }

    /// Hands the day back to you until `date` — no prompts until then.
    func pausePilot(until date: Date) {
        pilotPausedUntil = date
        pilotOffer = nil
        pilotLog.record(.pilotPaused(untilMinute: TimeFormatting.minutesFromMidnight(of: date)))
    }

    func resumePilot() {
        pilotPausedUntil = nil
        pilotQuietUntil = nil
    }

    // MARK: - Breaks

    /// The type a break of doing nothing runs as — the one the plan puts
    /// between focus blocks.
    var nothingBreakTypeId: String? {
        let types = sessionTypeStore.orderedTypes
        return types.first { $0.id == "break" }?.id ?? types.first { $0.mode == .break }?.id
    }

    var isOnNothingBreak: Bool {
        guard let session = activeSession else { return false }
        return session.typeId == nothingBreakTypeId
    }

    /// Covers the screen for a break still under way, when asked to, and
    /// takes the cover away otherwise.
    private func updateBreakOverlay() {
        #if os(macOS)
        if isOnNothingBreak, !isInOvertime, preferences.breakCoversScreen {
            breakOverlay.show(state: self)
        } else {
            breakOverlay.hide()
            if !isOnNothingBreak { breakInterrupted = false }
        }
        #endif
    }

    /// The break's sound, once per break: sound stopped partway through
    /// stays stopped, rather than coming back at the next +5.
    ///
    /// The breathing loop belongs to the break and ends with it, at the bell.
    /// Music carries on after — ending the break leaves it to you — and
    /// Music already playing when a break starts is left playing, with the
    /// loop a button away rather than talking over it.
    private func updateBreakMusic() {
        guard isOnNothingBreak, let session = activeSession else {
            musicStartedForBreak = nil
            breathingLoop.stop()
            return
        }
        if isInOvertime { breathingLoop.stop() }
        guard musicStartedForBreak != session.startDate else { return }
        musicStartedForBreak = session.startDate
        breathingLoop.rewind()
        #if os(macOS)
        switch preferences.breakSound {
        case .breathing:
            breakMusic.refreshPlayerState()
            if !breakMusic.isPlaying { breathingLoop.start() }
        case .playlist:
            breakMusic.startBreak(playlist: preferences.breakPlaylist)
        case .silence:
            breakMusic.refreshPlayerState()
        }
        #else
        // The phone has no playlist to offer: the loop, unless the break is
        // meant to be quiet or something's already playing.
        if preferences.breakSound != .silence, !BreathingLoop.otherAudioIsPlaying {
            breathingLoop.start()
        }
        #endif
    }

    /// The break the music was last started (or left alone) for.
    @ObservationIgnored private var musicStartedForBreak: Date?

    #if os(macOS)

    /// The Play and Pause button on the break overlay and the session's
    /// page: Music itself, now.
    /// One sound at a time: Music coming on stops the loop.
    func toggleMusic() {
        if breakMusic.isPlaying {
            breakMusic.pause()
        } else {
            breathingLoop.stop()
            breakMusic.resume()
        }
    }

    /// The playlist in place of whatever's playing — the loop included.
    func startBreakPlaylist() {
        breathingLoop.stop()
        breakMusic.play(playlist: preferences.breakPlaylist)
    }

    /// Whether to offer the playlist: there's one to switch to, and it isn't
    /// what's playing.
    var offersBreakPlaylist: Bool {
        isOnNothingBreak && !(breakMusic.isPlaying && breakMusic.isPlayingForBreak)
            && !preferences.breakPlaylist.trimmingCharacters(in: .whitespaces).isEmpty
    }

    #endif

    /// The loop on or off. On pauses Music rather than playing over it —
    /// on the phone, its audio session pauses whatever was playing.
    func toggleBreathingLoop() {
        if breathingLoop.isPlaying {
            breathingLoop.stop()
        } else {
            #if os(macOS)
            if breakMusic.isPlaying { breakMusic.pause() }
            #endif
            breathingLoop.start()
        }
    }

    /// Puts the plan's next step to you now rather than at the next tick —
    /// after a session ends early, or the write-up that followed it closes.
    private func promptWhatsNext() {
        // Ending it, or closing the write-up, was a click: you're here.
        pilotTick(now: Date(), secondsSinceInput: 0)
    }

    /// "End break": over now, and on to whatever's next. No questions — a
    /// break cut short is its own answer.
    func endBreakEarly() {
        guard let session = activeSession, isOnNothingBreak else { return }
        recordSession(session: session, elapsed: session.elapsed, via: .end)
        cleanupSession()
        syncService.push()
        promptWhatsNext()
    }

    /// Typing through a break is the break not happening. Noted once per
    /// break, after a grace for finishing the click that started it.
    private func noteBreakInput(now: Date, secondsSinceInput: TimeInterval) {
        guard isOnNothingBreak, !isInOvertime, !breakInterrupted,
              let session = activeSession, now.timeIntervalSince(session.startDate) > 20,
              secondsSinceInput < 3 else { return }
        breakInterrupted = true
        pilotLog.record(.breakInterrupted)
    }

    // MARK: - Away

    #if os(macOS)
    /// A stretch this long with no input counts as having gone.
    static let awayAfter: TimeInterval = 10 * 60

    /// Notices you leaving and coming back. A focus session doesn't carry on
    /// without you — it ends at your last keystroke, so an hour away isn't
    /// logged as an hour's work. Calls are exempt, since you can be on one
    /// without touching anything, and so are breaks, where being away is the
    /// point. Back after a while with nothing running, you're asked what the
    /// time was, so lunch gets logged without logging it.
    private func noteAway(now: Date, secondsSinceInput: TimeInterval) {
        guard todayContext.startedAt != nil, todayContext.endedAt == nil else {
            awaySince = nil
            return
        }
        let lastInput = now.addingTimeInterval(-secondsSinceInput)
        if secondsSinceInput >= Self.awayAfter {
            if awaySince == nil { awaySince = lastInput }
            if let session = activeSession,
               let config = sessionTypeStore.config(for: session.typeId),
               config.mode == .focus, session.typeId != sessionType(for: .meeting)?.id {
                recordSession(session: session, elapsed: max(0, lastInput.timeIntervalSince(session.startDate)),
                              via: .away)
                cleanupSession()
                syncService.push()
            }
            return
        }
        guard let since = awaySince else { return }
        awaySince = nil
        guard activeSession == nil, lastInput.timeIntervalSince(since) >= 15 * 60 else { return }
        awayReturn = AwaySpan(from: since, to: lastInput, typeIds: awayChoices())
    }

    /// The anchors still to happen today (lunch, a workout), then a plain
    /// break — what time away most likely was.
    private func awayChoices() -> [String] {
        let template = template(for: todayContext.resolvedDayType)
        let focusTypeId = sessionType(for: .focusHold)?.id
        let done = Set(statsStore.today.sessionLog.map(\.category))
        var ids = template.anchors.map(\.typeId).filter { $0 != focusTypeId && !done.contains($0) }
        if let breakType = sessionTypeStore.orderedTypes.first(where: { $0.id == "break" })?.id {
            ids.append(breakType)
        }
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted && sessionTypeStore.config(for: $0) != nil }
    }

    /// Every other type, for when it was none of the likely ones.
    func awayOtherTypes(_ away: AwaySpan) -> [SessionTypeConfig] {
        sessionTypeStore.orderedTypes.filter { !away.typeIds.contains($0.id) }
    }

    /// Files the time away as a session of the chosen type, or as nothing.
    func answerAway(typeId: String?) {
        guard let away = awayReturn else { return }
        awayReturn = nil
        let minutes = Int(away.to.timeIntervalSince(away.from) / 60)
        pilotLog.record(.awayAnswered(typeId: typeId, minutes: minutes))
        guard let typeId, let config = sessionTypeStore.config(for: typeId) else { return }
        let duration = away.to.timeIntervalSince(away.from)
        let session = Session(typeId: typeId, mode: config.mode, totalDuration: duration,
                              startDate: away.from, targetEndDate: away.to)
        recordSession(session: session, elapsed: duration, via: .away)
        syncService.push()
        refreshPlan()
    }
    #endif

    // MARK: - Posture

    /// Switches posture — answering the prompt, or from the session bar's
    /// own Stand up / Sit down before one was due.
    func acceptPostureSwitch() {
        let prompted = posturePrompt != nil
        sitStandManager.toggle()
        posturePrompt = nil
        pilotLog.record(.postureSwitched(to: sitStandManager.currentPhase, prompted: prompted))
    }

    func dismissPosturePrompt() {
        pilotLog.record(.postureSnoozed(phase: sitStandManager.currentPhase))
        sitStandManager.dismissPrompt()
        posturePrompt = nil
    }

    // MARK: - Reminders, while the phone is put away

    /// Hands the system everything the day will want to say before the app
    /// next runs — the session's end, the next stand-up, the plan's changes —
    /// and brings the Live Activity up to date. Called wherever any of those
    /// may have moved. The Mac says each as it comes due, and needs neither.
    ///
    /// `force` when it follows something you just did, so a reminder you've
    /// already answered doesn't arrive a moment later anyway.
    func updateReminders(now: Date = Date(), force: Bool = false) {
        #if os(iOS)
        guard !SyncService.isRunningTests, !isOnboarding else { return }
        let holds = holdsDay(now: now)
        // A phone that doesn't run the day still looks after its own session.
        let ownSession = holds || !preferences.runsDayHere
        let session = ownSession ? activeSession : nil
        var input = Reminders.Input(
            now: now, session: session,
            posture: session != nil && sitStandManager.isActive ? sitStandManager.snapshot : nil,
            plan: nil, dayEnd: nil,
            quietUntil: [pilotQuietUntil, pilotPausedUntil].compactMap { $0 }.max(),
            typeName: { [sessionTypeStore] in sessionTypeStore.displayConfig(for: $0)?.name })
        if holds, preferences.pilotLevel.prompts, let plan = todayPlan, !isDayEnded {
            input.plan = plan
            input.dayEnd = TimeOfDay.date(fromMinuteOfDay: endMinute(of: todayContext), on: now)
            input.isDeparture = { [weak self] in self?.isDeparture($0) ?? false }
        }
        notificationService.schedule(Reminders.make(input), now: now, force: force)
        updateLiveActivity(now: now)
        #endif
    }

    /// A reminder answered from its notification, maybe with the app launched
    /// in the background just for it. Does what the same button in the app
    /// does — so long as this device still holds the day it was about.
    func handleReminderAction(_ kind: Reminder.Kind, _ action: Reminder.Action, _ info: [AnyHashable: Any]) {
        let now = Date()
        defer { updateReminders(now: now, force: true) }
        if info["snooze"] as? Bool == true {
            switch kind {
            case .posture:
                if sitStandManager.isActive { dismissPosturePrompt() }
            case .plan:
                pilotOffer = nil
                pilotQuietUntil = now.addingTimeInterval(10 * 60)
                pilotLog.record(.pilotSkipped(typeId: info["typeId"] as? String ?? "", snoozed: true))
            case .dayEnd:
                // "Keep going": not asked again today.
                pilotOffer = nil
                pilotQuietUntil = Calendar.current.date(byAdding: .day, value: 1,
                                                       to: Calendar.current.startOfDay(for: now))
            case .sessionEnd:
                break
            }
            return
        }
        if let anchorId = info["anchorId"] as? String,
           info["skip"] as? Bool == true || info["notToday"] as? Bool == true {
            pilotOffer = nil
            if info["notToday"] as? Bool == true {
                dropAnchor(anchorId, now: now)
            } else {
                deferAnchor(anchorId, now: now)
            }
            pilotLog.record(.pilotSkipped(typeId: info["typeId"] as? String ?? "", snoozed: false))
            return
        }
        if info["extend"] as? Bool == true {
            if activeSession != nil { addFiveMinutes() }
            return
        }
        switch action {
        case .stand, .sit:
            guard sitStandManager.isActive,
                  sitStandManager.currentPhase.next == (action == .stand ? .stand : .sit) else { return }
            acceptPostureSwitch()
        case .start, .switchTo:
            guard holdsDay(now: now), let typeId = info["typeId"] as? String,
                  sessionTypeStore.config(for: typeId) != nil, activeSession?.typeId != typeId else { return }
            let end = (info["blockEnd"] as? Double).map(Date.init(timeIntervalSince1970:))
                ?? now.addingTimeInterval(TimeInterval(preferences.focusBlockMinutes) * 60)
            pilotOffer = nil
            selectedTypeId = typeId
            selectPreset(max(5, Int((end.timeIntervalSince(now) / 60).rounded())))
            startSession(via: .autopilot, asksAboutOutgoing: false)
        case .end:
            guard let session = activeSession else { return }
            if kind == .sessionEnd {
                if isOnNothingBreak { endBreakEarly() } else { endSession() }
            } else {
                pilotOffer = nil
                recordSession(session: session, elapsed: session.elapsed, via: .autopilot)
                cleanupSession()
                syncService.push()
            }
        case .dayEnd:
            guard holdsDay(now: now), !isDayEnded else { return }
            endDay(now: now)
        case .none:
            break
        }
    }

    #if os(iOS)
    /// The Live Activity's buttons.
    func handleActivityCommand(_ command: SessionActivityCommand) {
        guard activeSession != nil else { return }
        switch command {
        case .posture:
            if sitStandManager.isActive { acceptPostureSwitch() }
        case .extend:
            addFiveMinutes()
        case .end:
            if isOnNothingBreak { endBreakEarly() } else { endSession() }
        }
        updateReminders(force: true)
    }

    /// The session as the Live Activity draws it — or, between sessions on a
    /// day run from here, what's next; nothing otherwise.
    private func updateLiveActivity(now: Date) {
        sessionActivity.show(liveActivityState(now: now))
    }

    func liveActivityState(now: Date = Date()) -> SessionActivityAttributes.ContentState? {
        guard preferences.liveActivityEnabled, preferences.sessionsEnabled else { return nil }
        let next = upcomingPlan(now: now).first { block in
            guard let session = activeSession else { return block.start >= now.addingTimeInterval(-60) }
            return block.typeId != session.typeId && block.start >= session.startDate
        }
        let nextConfig = next?.typeId.flatMap { sessionTypeStore.displayConfig(for: $0) }
        if let session = activeSession, let config = sessionTypeStore.displayConfig(for: session.typeId) {
            var state = SessionActivityAttributes.ContentState(
                typeName: config.name, icon: config.icon, color: config.colorName,
                startDate: session.startDate, endDate: session.targetEndDate,
                isBreak: config.mode == .break,
                nextTitle: next?.title, nextAt: next?.start, nextColor: nextConfig?.colorName)
            if sitStandManager.isActive {
                let posture = sitStandManager.snapshot
                let since = now.addingTimeInterval(-posture.phaseElapsed(at: now))
                state.posture = posture.phase.rawValue
                state.postureSince = since
                state.postureDue = since.addingTimeInterval(posture.phaseLimit)
            }
            return state
        }
        // Between sessions: only while the day's plan runs from here, so a
        // session started from a notification can still show.
        guard holdsDay(now: now), todayPlan != nil, !isDayEnded, let next else { return nil }
        // Counting down from the top of the day rather than from now, so the
        // state is the same each time it's worked out and nothing is sent.
        return SessionActivityAttributes.ContentState(
            typeName: nil, icon: nextConfig?.icon ?? "clock", color: nextConfig?.colorName ?? .orange,
            startDate: Calendar.current.startOfDay(for: now), endDate: next.start, isBreak: false,
            nextTitle: next.title, nextAt: next.start, nextColor: nextConfig?.colorName)
    }
    #endif

    // MARK: - Idle nudge

    /// Called by IdleNudger: at the computer during work hours with no
    /// session running. Shown in place of the Day view's idle row.
    func showIdleNudge() {
        // A session running on another device is a session.
        guard idleNudgesEnabled, preferences.sessionsEnabled, liveSession() == nil else { return }
        mode = .day
        isIdleNudgeVisible = true
        bringWindowToFront?()
        pilotLog.record(.idleNudgeShown)
    }

    /// `startingSession` when it's closed by its own Start Session button,
    /// which is the nudge working rather than being waved away.
    func dismissIdleNudge(startingSession: Bool = false) {
        if isIdleNudgeVisible {
            pilotLog.record(.idleNudgeClosed(startingSession: startingSession))
        }
        isIdleNudgeVisible = false
        idleNudger.noteSessionActivity()
    }

    // MARK: - Day start

    #if os(macOS)
    /// Called by IdleNudger the first time a day's sustained use is seen.
    func noteDayStarted(_ start: DayStartDetector.DayStart) {
        pilotLog.record(.dayStarted(restObserved: start.restObserved), at: start.at)
        presentMorningIfDue()
    }
    #endif

    // MARK: - Private

    private func setupCallbacks() {
        timerEngine.onTick = { [weak self] _ in
            guard let self else { return }
            self.sitStandManager.tick()
            self.updateMenuBarTitle()
        }

        timerEngine.onComplete = { [weak self] in
            guard let self, self.activeSession != nil else { return }
            // A sound, not a notification: the planner says what comes next,
            // and the session runs on into overtime until you move on.
            self.notificationService.playSessionEndSound()
            self.beginOvertime()
        }

        sitStandManager.onChange = { [weak self] in
            self?.postureDidChange()
        }

        sitStandManager.onPromptSwitch = { [weak self] suggestedPhase in
            guard let self else { return }
            // Switching sessions re-arms the clock while its prompt is still
            // on screen; that's the same question, not a second one.
            guard self.posturePrompt != suggestedPhase else { return }
            self.pilotLog.record(.posturePrompted(to: suggestedPhase))
            self.posturePrompt = suggestedPhase
            // The Mac's prompt panel puts it in front of whatever you're
            // working in; the phone's foot shows it while the app is open,
            // and the reminder scheduled for this moment says it otherwise.
        }
    }

    /// The planned time is up, but the session keeps accruing until the user
    /// moves on — matching the old completion-screen overtime behavior.
    private func beginOvertime() {
        isInOvertime = true
        // The break is over; the overlay and the loop go with it.
        updateBreakOverlay()
        updateBreakMusic()
        // Every fifty minutes the window leaping forward would be the
        // autopilot's opposite; its banner and notification are enough.
        if !isPiloting { bringWindowToFront?() }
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
    private func recordSession(session: Session, elapsed: TimeInterval,
                               via source: PilotEvent.EndSource) -> SessionEntry? {
        // Every end goes in the pilot log, the ones too short to keep
        // included: a session abandoned in its first minute says something.
        let kept = elapsed > 120
        pilotLog.record(.sessionEnded(typeId: session.typeId, plannedSeconds: Int(session.totalDuration),
                                      elapsedSeconds: Int(elapsed), via: source, kept: kept))
        // Drop trivially short sessions so they don't clutter the day's log.
        guard kept else { return nil }
        // Already logged — by another device that held the day, synced here
        // before this one heard it had let go.
        if statsStore.today.sessionLog.contains(where: {
            !$0.isNote && $0.category == session.typeId
                && abs($0.startDate.timeIntervalSince(session.startDate)) < 1
        }) { return nil }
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

    /// Stops the prompt after every session, whatever its type — the prompt's
    /// own "Show these summaries after each session", unticked. Each type
    /// keeps its own switch in Settings, so one can be turned back on alone.
    func stopReflectionPrompts() {
        for config in sessionTypeStore.types where config.reflectionEnabled {
            var updated = config
            updated.reflectionEnabled = false
            sessionTypeStore.update(updated)
        }
    }

    /// Opens an empty form with nothing behind it — anything worth writing
    /// down that no session prompted.
    func beginNewEntry() {
        let now = Date()
        activePanel = nil
        pendingReflection = PendingReflection(
            entryId: UUID(),
            typeId: "",
            startDate: now,
            endDate: now,
            initialReflection: nil,
            source: .newEntry,
            isNote: true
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
            isNote: entry.isNote
        )
        bringWindowToFront?()
    }

    /// Save on the prompt. An untouched just-completed form saves nothing, so
    /// it reads the same as Skip. In edit mode, an empty reflection acts as a
    /// dated clearing marker so another device cannot resurrect old answers.
    /// `date` overrides when a standalone entry is filed — something written
    /// up after the fact still lands at the time it happened.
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
        promptWhatsNext()
    }

    func dismissReflection() {
        pendingReflection = nil
        promptWhatsNext()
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
        updateBreakOverlay()
        updateBreakMusic()
        refreshPlan()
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
}

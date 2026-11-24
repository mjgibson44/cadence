import Foundation
import Observation

/// The settings that are choices rather than data: how long a posture phase
/// runs, when the idle reminder is allowed to fire, how long a recommended
/// block should be. Stored in UserDefaults under the `cadence.` prefix that
/// `resetAllData` sweeps, so erasing everything erases these too.
///
/// Deliberately *not* synced. Everything here describes how you work at this
/// machine — a Mac that watches for idle time and a phone that can't, a
/// desk that raises and a sofa that doesn't — and the one setting that does
/// have to agree across devices, the sit/stand ratio, travels inside the
/// posture clock itself instead, where the devices already merge.
/// What a break sounds like.
enum BreakSound: String, Codable, CaseIterable {
    /// The breathing loop, with the light on the break's screen in time.
    case breathing
    /// `breakPlaylist` from the Music app, shuffled.
    case playlist
    case silence

    var label: String {
        switch self {
        case .breathing: "Breathing loop"
        case .playlist: "Music playlist"
        case .silence: "Nothing"
        }
    }
}

@Observable
final class PreferencesStore {

    /// What a fresh install runs on — the values that were hard-coded before
    /// any of this was settable, so upgrading changes nothing until asked.
    enum Default {
        static let sitMinutes = Int(Constants.SitStand.sitDuration / 60)
        static let standMinutes = Int(Constants.SitStand.standDuration / 60)
        static let idleNudgesEnabled = false
        static let idleAfterMinutes = 5
        /// 8am to 4pm, weekdays — the hours the reminder used to hard-code.
        static let workdayStartMinute = 8 * 60
        static let workdayEndMinute = 16 * 60
        static let workdayWeekdaysOnly = true
        static let suggestionsEnabled = true
        static let focusBlockMinutes = Constants.Suggestions.focusBlockMinutes
        static let breakBlockMinutes = Constants.Suggestions.breakMinutes
        static let suggestionsFollowCalendar = true
        /// Prompts at each change, and leaves the switching to you. Builds
        /// that started sessions by themselves stored levels this one doesn't
        /// know; those read as this.
        static let autopilotLevel = Autopilot.Level.guide
        static let breakBlocksWorkSites = true
        static let breakCoversScreen = true
        /// The breathing loop: the break's own sound, and what the light on
        /// its screen keeps time with.
        static let breakSound = BreakSound.breathing
        static let breakPlaylist = ""
        /// Everything Lantern does is on until it's switched off.
        static let sessionsEnabled = true
        static let habitsEnabled = true
        static let sleepEnabled = true
        /// The Mac has always run the day; the phone only once asked to, so
        /// an update changes nothing on a phone that was only looking.
        #if os(macOS)
        static let runsDayHere = true
        #else
        static let runsDayHere = false
        #endif
        /// The day starts on the Mac: a phone opened in the morning to tick
        /// a habit shouldn't put the Day Planner in the way.
        #if os(macOS)
        static let startsDayHere = true
        #else
        static let startsDayHere = false
        #endif
        /// The running session on the Lock Screen and in StandBy (iPhone).
        static let liveActivityEnabled = true
    }

    /// What each setting will accept. The UI clamps to these too, but a value
    /// arriving from an older build's defaults goes through here as well.
    enum Limits {
        static let phaseMinutes = 5...180
        static let idleAfterMinutes = 1...120
        static let blockMinutes = 5...240
        /// Minute-of-day, so a range can be half past something.
        static let minuteOfDay = 0...(24 * 60)
    }

    // MARK: - Sit / stand

    /// How long each posture phase runs before Cadence asks you to switch.
    /// Read by the sit/stand clock, which carries them so the other device
    /// prompts on the same schedule.
    var sitMinutes: Int {
        didSet { if held(\.sitMinutes, to: Limits.phaseMinutes) { save() } }
    }
    var standMinutes: Int {
        didSet { if held(\.standMinutes, to: Limits.phaseMinutes) { save() } }
    }

    /// The pair as the clock wants them.
    var postureLimits: PostureLimits {
        PostureLimits(sit: TimeInterval(sitMinutes) * 60,
                      stand: TimeInterval(standMinutes) * 60)
    }

    // MARK: - Idle reminder

    var idleNudgesEnabled: Bool {
        didSet { save() }
    }
    /// How long you can be at the computer with no session running before the
    /// reminder is allowed to fire.
    var idleAfterMinutes: Int {
        didSet { if held(\.idleAfterMinutes, to: Limits.idleAfterMinutes) { save() } }
    }
    /// The window the reminder is awake in, as minutes from midnight. A start
    /// past the end means the window wraps over midnight, which is what a
    /// night shift looks like.
    var workdayStartMinute: Int {
        didSet { if held(\.workdayStartMinute, to: Limits.minuteOfDay) { save() } }
    }
    var workdayEndMinute: Int {
        didSet { if held(\.workdayEndMinute, to: Limits.minuteOfDay) { save() } }
    }
    var workdayWeekdaysOnly: Bool {
        didSet { save() }
    }

    // MARK: - Recommendations

    /// Off hides the "up next" chip on the idle bar and stops the reminder
    /// offering a type to start.
    var suggestionsEnabled: Bool {
        didSet { save() }
    }
    /// How long a recommended focus block and a recommended break run.
    var focusBlockMinutes: Int {
        didSet { if held(\.focusBlockMinutes, to: Limits.blockMinutes) { save() } }
    }
    var breakBlockMinutes: Int {
        didSet { if held(\.breakBlockMinutes, to: Limits.blockMinutes) { save() } }
    }
    /// Whether a recommendation may be shortened to land before the next
    /// calendar event, and lengthened into a Meeting when one is starting.
    var suggestionsFollowCalendar: Bool {
        didSet { save() }
    }

    // MARK: - Autopilot

    /// How much of the plan runs itself — a per-machine choice, like the
    /// rest of these.
    var autopilotLevel: Autopilot.Level {
        didSet { save() }
    }

    /// This device can run the day: plan it, prompt through it, and hold the
    /// session and sit/stand clock — one device at a time, handed over with
    /// Take over. Always on for the Mac; the phone's switch in Settings → Day.
    var runsDayHere: Bool {
        didSet { save() }
    }

    /// The device the day is started on: it opens the Day Planner the first
    /// time it's used on a working morning. Another device that runs the day
    /// still can — from its Day Planner, by starting a session, or with Take
    /// over — it just doesn't ask.
    var startsDayHere: Bool {
        didSet { save() }
    }

    /// The running session as a Live Activity, on the Lock Screen and in
    /// StandBy. iPhone only.
    var liveActivityEnabled: Bool {
        didSet { save() }
    }

    // MARK: - Breaks

    /// During a Break, the browsers block the work sites list rather than
    /// the distraction list.
    var breakBlocksWorkSites: Bool {
        didSet { save() }
    }
    /// During a Break, a full-screen overlay covers every display (macOS).
    var breakCoversScreen: Bool {
        didSet { save() }
    }
    /// What a Break sounds like (macOS). Music already playing when one
    /// starts is left playing whichever this is, with the loop a button away.
    var breakSound: BreakSound {
        didSet { save() }
    }
    /// For `BreakSound.playlist`; empty plays whatever's queued in Music.
    var breakPlaylist: String {
        didSet { save() }
    }

    // MARK: - Features

    /// The parts of Lantern in use. Off hides a part everywhere it shows —
    /// its card, its + item, its rows and its figures — and keeps its data,
    /// so switching it back on picks up where it was left. The day planner
    /// has no switch of its own here: it's the autopilot's Off.
    var sessionsEnabled: Bool {
        didSet { save() }
    }
    var habitsEnabled: Bool {
        didSet { save() }
    }
    var sleepEnabled: Bool {
        didSet { save() }
    }

    /// The autopilot as the app runs it: the plan is made of sessions, so
    /// with sessions off there's nothing to plan, whatever the level says.
    /// The level itself is left as chosen, for when sessions come back.
    var pilotLevel: Autopilot.Level {
        sessionsEnabled && runsDayHere ? autopilotLevel : .off
    }

    /// Whether this device plans the day — the switch onboarding shows for it.
    var plansDay: Bool { pilotLevel != .off }

    // MARK: - Onboarding

    /// Set once the first-run flow is finished *or* skipped — either way the
    /// user has answered it, and it doesn't come back.
    var hasCompletedOnboarding: Bool {
        didSet { save() }
    }

    // MARK: - Lifecycle

    /// Fired after any change, once the new value is stored. AppState uses it
    /// to push the sit/stand ratio onto the running clock.
    var onChange: (() -> Void)?

    /// False in tests and in the onboarding preview, so neither writes over
    /// the real settings.
    private let persisted: Bool
    private static let key = "cadence.preferences"

    init(persisted: Bool = true) {
        self.persisted = persisted
        let stored = persisted ? Self.load() : Stored()
        sitMinutes = Self.clamp(stored.sitMinutes, Limits.phaseMinutes)
        standMinutes = Self.clamp(stored.standMinutes, Limits.phaseMinutes)
        idleNudgesEnabled = stored.idleNudgesEnabled
        idleAfterMinutes = Self.clamp(stored.idleAfterMinutes, Limits.idleAfterMinutes)
        workdayStartMinute = Self.clamp(stored.workdayStartMinute, Limits.minuteOfDay)
        workdayEndMinute = Self.clamp(stored.workdayEndMinute, Limits.minuteOfDay)
        workdayWeekdaysOnly = stored.workdayWeekdaysOnly
        suggestionsEnabled = stored.suggestionsEnabled
        focusBlockMinutes = Self.clamp(stored.focusBlockMinutes, Limits.blockMinutes)
        breakBlockMinutes = Self.clamp(stored.breakBlockMinutes, Limits.blockMinutes)
        suggestionsFollowCalendar = stored.suggestionsFollowCalendar
        autopilotLevel = stored.autopilotLevel
        breakBlocksWorkSites = stored.breakBlocksWorkSites
        breakCoversScreen = stored.breakCoversScreen
        breakSound = stored.breakSound
        breakPlaylist = stored.breakPlaylist
        sessionsEnabled = stored.sessionsEnabled
        habitsEnabled = stored.habitsEnabled
        sleepEnabled = stored.sleepEnabled
        runsDayHere = stored.runsDayHere
        startsDayHere = stored.startsDayHere
        liveActivityEnabled = stored.liveActivityEnabled
        hasCompletedOnboarding = stored.hasCompletedOnboarding
    }

    /// Back to the shipped defaults, onboarding included — so a reset really
    /// does hand back a first run.
    func resetToDefaults() {
        let fresh = Stored()
        sitMinutes = fresh.sitMinutes
        standMinutes = fresh.standMinutes
        idleNudgesEnabled = fresh.idleNudgesEnabled
        idleAfterMinutes = fresh.idleAfterMinutes
        workdayStartMinute = fresh.workdayStartMinute
        workdayEndMinute = fresh.workdayEndMinute
        workdayWeekdaysOnly = fresh.workdayWeekdaysOnly
        suggestionsEnabled = fresh.suggestionsEnabled
        focusBlockMinutes = fresh.focusBlockMinutes
        breakBlockMinutes = fresh.breakBlockMinutes
        suggestionsFollowCalendar = fresh.suggestionsFollowCalendar
        autopilotLevel = fresh.autopilotLevel
        breakBlocksWorkSites = fresh.breakBlocksWorkSites
        breakCoversScreen = fresh.breakCoversScreen
        breakSound = fresh.breakSound
        breakPlaylist = fresh.breakPlaylist
        sessionsEnabled = fresh.sessionsEnabled
        habitsEnabled = fresh.habitsEnabled
        sleepEnabled = fresh.sleepEnabled
        runsDayHere = fresh.runsDayHere
        startsDayHere = fresh.startsDayHere
        liveActivityEnabled = fresh.liveActivityEnabled
        hasCompletedOnboarding = fresh.hasCompletedOnboarding
    }

    // MARK: - Working hours

    /// Whether `date` falls inside the configured working window. The one
    /// question the idle reminder asks of this whole type.
    func isWithinWorkday(_ date: Date, calendar: Calendar = .current) -> Bool {
        if workdayWeekdaysOnly {
            let weekday = calendar.component(.weekday, from: date) // 1 = Sun
            guard (2...6).contains(weekday) else { return false }
        }
        // An empty window is off, not "all day": dragging the two ends
        // together should quiet the reminder, not make it constant.
        guard workdayStartMinute != workdayEndMinute else { return false }
        let components = calendar.dateComponents([.hour, .minute], from: date)
        let minute = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        if workdayStartMinute < workdayEndMinute {
            return minute >= workdayStartMinute && minute < workdayEndMinute
        }
        // Wraps past midnight: inside means after the start or before the end.
        return minute >= workdayStartMinute || minute < workdayEndMinute
    }

    // MARK: - Persistence

    /// The on-disk shape. Every field has a default, so a build that adds one
    /// reads an older file without losing the rest of it.
    struct Stored: Codable {
        var sitMinutes = Default.sitMinutes
        var standMinutes = Default.standMinutes
        var idleNudgesEnabled = Default.idleNudgesEnabled
        var idleAfterMinutes = Default.idleAfterMinutes
        var workdayStartMinute = Default.workdayStartMinute
        var workdayEndMinute = Default.workdayEndMinute
        var workdayWeekdaysOnly = Default.workdayWeekdaysOnly
        var suggestionsEnabled = Default.suggestionsEnabled
        var focusBlockMinutes = Default.focusBlockMinutes
        var breakBlockMinutes = Default.breakBlockMinutes
        var suggestionsFollowCalendar = Default.suggestionsFollowCalendar
        var autopilotLevel = Default.autopilotLevel
        var breakBlocksWorkSites = Default.breakBlocksWorkSites
        var breakCoversScreen = Default.breakCoversScreen
        var breakSound = Default.breakSound
        /// The on-off switch `breakSound` replaced — read from older files
        /// only, so music switched off stays off. Never written.
        var breakPlaysMusic: Bool?
        var breakPlaylist = Default.breakPlaylist
        var sessionsEnabled = Default.sessionsEnabled
        var habitsEnabled = Default.habitsEnabled
        var sleepEnabled = Default.sleepEnabled
        var runsDayHere = Default.runsDayHere
        var startsDayHere = Default.startsDayHere
        var liveActivityEnabled = Default.liveActivityEnabled
        var hasCompletedOnboarding = false
        /// Which default break length this file has been brought up to. The
        /// shipped length went from 10 minutes to 5; a file still holding
        /// the old default is moved to the new one once, and a length chosen
        /// on purpose is left alone from then on.
        var breakDefaultRevision = 1

        init() {}

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
                (try? container.decodeIfPresent(T.self, forKey: key)) .flatMap { $0 } ?? fallback
            }
            sitMinutes = value(.sitMinutes, Default.sitMinutes)
            standMinutes = value(.standMinutes, Default.standMinutes)
            idleNudgesEnabled = value(.idleNudgesEnabled, Default.idleNudgesEnabled)
            idleAfterMinutes = value(.idleAfterMinutes, Default.idleAfterMinutes)
            workdayStartMinute = value(.workdayStartMinute, Default.workdayStartMinute)
            workdayEndMinute = value(.workdayEndMinute, Default.workdayEndMinute)
            workdayWeekdaysOnly = value(.workdayWeekdaysOnly, Default.workdayWeekdaysOnly)
            suggestionsEnabled = value(.suggestionsEnabled, Default.suggestionsEnabled)
            focusBlockMinutes = value(.focusBlockMinutes, Default.focusBlockMinutes)
            breakBlockMinutes = value(.breakBlockMinutes, Default.breakBlockMinutes)
            suggestionsFollowCalendar = value(.suggestionsFollowCalendar, Default.suggestionsFollowCalendar)
            autopilotLevel = value(.autopilotLevel, Default.autopilotLevel)
            breakBlocksWorkSites = value(.breakBlocksWorkSites, Default.breakBlocksWorkSites)
            breakCoversScreen = value(.breakCoversScreen, Default.breakCoversScreen)
            breakPlaysMusic = (try? container.decodeIfPresent(Bool.self, forKey: .breakPlaysMusic)) ?? nil
            // Breaks that played music before the loop existed get the loop:
            // it's what a break is now. Ones that were kept quiet stay quiet.
            breakSound = value(.breakSound, breakPlaysMusic == false ? .silence : Default.breakSound)
            breakPlaylist = value(.breakPlaylist, Default.breakPlaylist)
            sessionsEnabled = value(.sessionsEnabled, Default.sessionsEnabled)
            habitsEnabled = value(.habitsEnabled, Default.habitsEnabled)
            sleepEnabled = value(.sleepEnabled, Default.sleepEnabled)
            runsDayHere = value(.runsDayHere, Default.runsDayHere)
            startsDayHere = value(.startsDayHere, Default.startsDayHere)
            liveActivityEnabled = value(.liveActivityEnabled, Default.liveActivityEnabled)
            hasCompletedOnboarding = value(.hasCompletedOnboarding, false)
            breakDefaultRevision = value(.breakDefaultRevision, 0)
        }
    }

    private func save() {
        defer { onChange?() }
        guard persisted else { return }
        var stored = Stored()
        stored.sitMinutes = sitMinutes
        stored.standMinutes = standMinutes
        stored.idleNudgesEnabled = idleNudgesEnabled
        stored.idleAfterMinutes = idleAfterMinutes
        stored.workdayStartMinute = workdayStartMinute
        stored.workdayEndMinute = workdayEndMinute
        stored.workdayWeekdaysOnly = workdayWeekdaysOnly
        stored.suggestionsEnabled = suggestionsEnabled
        stored.focusBlockMinutes = focusBlockMinutes
        stored.breakBlockMinutes = breakBlockMinutes
        stored.suggestionsFollowCalendar = suggestionsFollowCalendar
        stored.autopilotLevel = autopilotLevel
        stored.breakBlocksWorkSites = breakBlocksWorkSites
        stored.breakCoversScreen = breakCoversScreen
        stored.breakSound = breakSound
        stored.breakPlaylist = breakPlaylist
        stored.sessionsEnabled = sessionsEnabled
        stored.habitsEnabled = habitsEnabled
        stored.sleepEnabled = sleepEnabled
        stored.runsDayHere = runsDayHere
        stored.startsDayHere = startsDayHere
        stored.liveActivityEnabled = liveActivityEnabled
        stored.hasCompletedOnboarding = hasCompletedOnboarding
        stored.breakDefaultRevision = 1
        guard let data = try? JSONEncoder().encode(stored) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }

    private static func load() -> Stored {
        guard let data = UserDefaults.standard.data(forKey: Self.key),
              let stored = try? JSONDecoder().decode(Stored.self, from: data) else {
            var stored = Stored()
            // The idle switch predates this store; carry the old key's value
            // forward rather than switching the reminder back on for anyone
            // who had turned it off.
            if let legacy = UserDefaults.standard.object(forKey: legacyIdleKey) as? Bool {
                stored.idleNudgesEnabled = legacy
            }
            return stored
        }
        return migrated(stored)
    }

    /// Brings an older file up to today's defaults where it never chose
    /// otherwise.
    static func migrated(_ stored: Stored) -> Stored {
        var stored = stored
        if stored.breakDefaultRevision < 1 {
            if stored.breakBlockMinutes == 10 { stored.breakBlockMinutes = Default.breakBlockMinutes }
            stored.breakDefaultRevision = 1
        }
        return stored
    }

    private static let legacyIdleKey = "cadence.idleNudges.enabled"

    /// Keeps a value inside its range. The steppers can't produce one outside
    /// it, so this is for values read back from disk.
    private static func clamp(_ value: Int, _ range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }

    /// Clamps a setting back into range from inside its own `didSet`, and
    /// reports whether the caller should go on to save.
    ///
    /// The obvious spelling — `value = clamp(value)` straight in the `didSet`
    /// — is an infinite loop here. On a plain stored property, assigning
    /// inside `didSet` doesn't re-trigger it; but `@Observable` rewrites
    /// stored properties as computed ones over a backing field, so the
    /// assignment goes through the setter again and `didSet` re-enters until
    /// the stack runs out. It took every write to one of these settings with
    /// it, which is every stepper in Settings and in onboarding.
    ///
    /// So: assign only when the clamp actually changes something, and let the
    /// re-entrant pass be the one that saves.
    private func held(_ keyPath: ReferenceWritableKeyPath<PreferencesStore, Int>,
                      to range: ClosedRange<Int>) -> Bool {
        let value = self[keyPath: keyPath]
        let clamped = Self.clamp(value, range)
        guard value != clamped else { return true }
        self[keyPath: keyPath] = clamped
        return false
    }
}

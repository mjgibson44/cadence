import XCTest
@testable import Cadence

/// The post-session prompt: what it stores, how it survives a decode, and how
/// it reaches the other device.
final class SessionReflectionTests: XCTestCase {

    private func entry(id: UUID = UUID(), endingAt end: Date = Date()) -> SessionEntry {
        SessionEntry(
            id: id,
            category: "focus",
            durationSeconds: 45 * 60,
            startDate: end.addingTimeInterval(-45 * 60),
            endDate: end
        )
    }

    // MARK: - Model

    func testEmptyWhenNothingWasAnswered() {
        XCTAssertTrue(SessionReflection().isEmpty)
        XCTAssertTrue(SessionReflection(notes: "   \n ").isEmpty)
        XCTAssertFalse(SessionReflection(mood: .meh).isEmpty)
        XCTAssertFalse(SessionReflection(feelings: ["Tired"]).isEmpty)
        XCTAssertFalse(SessionReflection(health: ["Headache"]).isEmpty)
        XCTAssertFalse(SessionReflection(notes: "went well").isEmpty)
    }

    func testRoundTrips() throws {
        let original = SessionReflection(mood: .low, feelings: ["Tired", "Stuck"],
                                         health: ["Headache", "Hungry"], notes: "rough one")
        let decoded = try JSONDecoder().decode(
            SessionReflection.self, from: JSONEncoder().encode(original)
        )
        XCTAssertEqual(decoded.mood, .low)
        XCTAssertEqual(decoded.feelings, ["Tired", "Stuck"])
        XCTAssertEqual(decoded.health, ["Headache", "Hungry"])
        XCTAssertEqual(decoded.notes, "rough one")
    }

    /// Partial JSON must decode to "not answered" rather than throwing — a
    /// failure here would take the whole day's session log down with it.
    func testDecodesFromPartialJSON() throws {
        let json = Data(#"{"feelings":["Angry"]}"#.utf8)
        let decoded = try JSONDecoder().decode(SessionReflection.self, from: json)
        XCTAssertNil(decoded.mood)
        XCTAssertEqual(decoded.feelings, ["Angry"])
        XCTAssertEqual(decoded.health, [])
        XCTAssertEqual(decoded.notes, "")
    }

    /// Every session logged before this feature existed has no reflection key.
    func testSessionEntryDecodesWithoutAReflection() throws {
        let json = Data("""
        {"id":"\(UUID().uuidString)","category":"focus","durationSeconds":900,
         "startDate":0,"endDate":900}
        """.utf8)
        let decoded = try JSONDecoder().decode(SessionEntry.self, from: json)
        XCTAssertNil(decoded.reflection)
        XCTAssertEqual(decoded.category, "focus")
    }

    // MARK: - Attaching to a logged session

    func testRecordReturnsTheEntryItLogged() {
        var stats = DailyStats.empty()
        let focus = stats.recordFocusSession(durationSeconds: 900, standingSeconds: 0,
                                             typeId: "focus", startDate: Date())
        let rest = stats.recordBreakSession(durationSeconds: 300, typeId: "move", startDate: Date())
        XCTAssertEqual(stats.sessionLog.map(\.id), [focus.id, rest.id])
    }

    func testSetReflectionTargetsOneEntry() {
        var stats = DailyStats.empty()
        let first = stats.recordFocusSession(durationSeconds: 900, standingSeconds: 0,
                                             typeId: "focus", startDate: Date())
        let second = stats.recordFocusSession(durationSeconds: 900, standingSeconds: 0,
                                              typeId: "focus", startDate: Date())
        XCTAssertTrue(stats.setReflection(SessionReflection(mood: .great), forEntry: second.id))
        XCTAssertNil(stats.sessionLog.first { $0.id == first.id }?.reflection)
        XCTAssertEqual(stats.sessionLog.first { $0.id == second.id }?.reflection?.mood, .great)
    }

    func testSetReflectionReportsAMiss() {
        var stats = DailyStats.empty()
        XCTAssertFalse(stats.setReflection(SessionReflection(mood: .meh), forEntry: UUID()))
    }

    /// A session that ended just before midnight is reflected on afterwards,
    /// by which point it lives in yesterday rather than today.
    func testStoreFindsAnEntryOnAnEarlierDay() {
        let store = StatsStore(persisted: false)
        let old = entry(endingAt: Date().addingTimeInterval(-48 * 3600))
        var yesterday = DailyStats(date: "2020-01-01")
        yesterday.sessionLog = [old]
        store.seed(days: [yesterday])

        store.setReflection(SessionReflection(mood: .low, notes: "late one"), forEntry: old.id)

        let stored = store.allDays.flatMap(\.sessionLog).first { $0.id == old.id }
        XCTAssertEqual(stored?.reflection?.mood, .low)
        XCTAssertEqual(stored?.reflection?.notes, "late one")
    }

    // MARK: - Sync

    /// Without stamping the record with the reflection's own save time, both
    /// devices' copies tie on endDate and the merge keeps the local one —
    /// silently dropping a reflection written on the other device.
    func testReflectionMovesTheRecordsModifiedStamp() {
        let store = StatsStore(persisted: false)
        let ended = Date().addingTimeInterval(-3600)
        var reflected = entry(endingAt: ended)
        let savedAt = ended.addingTimeInterval(60)
        reflected.reflection = SessionReflection(mood: .great, savedAt: savedAt)
        var day = DailyStats(date: DailyStats.todayKey())
        day.sessionLog = [reflected]
        store.seed(days: [day])

        let record = store.sessionRecords().sessions[reflected.id.uuidString]
        XCTAssertEqual(record?.modified, savedAt)
    }

    func testReflectedCopyWinsTheMerge() throws {
        let ended = Date().addingTimeInterval(-3600)
        let shared = entry(endingAt: ended)

        // The other device answered the prompt for this same session.
        var theirs = shared
        theirs.reflection = SessionReflection(mood: .great, feelings: ["Energized"],
                                              savedAt: ended.addingTimeInterval(60))
        let remote = StatsStore(persisted: false)
        var remoteDay = DailyStats(date: DailyStats.todayKey())
        remoteDay.sessionLog = [theirs]
        remote.seed(days: [remoteDay])

        // This one only has the bare session.
        let local = StatsStore(persisted: false)
        var localDay = DailyStats(date: DailyStats.todayKey())
        localDay.sessionLog = [shared]
        local.seed(days: [localDay])

        local.merge(remoteData: try XCTUnwrap(remote.syncPayload()))

        let merged = local.allDays.flatMap(\.sessionLog).first { $0.id == shared.id }
        XCTAssertEqual(merged?.reflection?.mood, .great)
        XCTAssertEqual(merged?.reflection?.feelings, ["Energized"])
    }

    /// The reverse direction must not undo it: an un-reflected copy is older
    /// information and loses.
    func testUnreflectedCopyDoesNotClobberAReflection() throws {
        let ended = Date().addingTimeInterval(-3600)
        let shared = entry(endingAt: ended)

        let bare = StatsStore(persisted: false)
        var bareDay = DailyStats(date: DailyStats.todayKey())
        bareDay.sessionLog = [shared]
        bare.seed(days: [bareDay])

        var mine = shared
        mine.reflection = SessionReflection(mood: .meh, savedAt: ended.addingTimeInterval(60))
        let local = StatsStore(persisted: false)
        var localDay = DailyStats(date: DailyStats.todayKey())
        localDay.sessionLog = [mine]
        local.seed(days: [localDay])

        local.merge(remoteData: try XCTUnwrap(bare.syncPayload()))

        let merged = local.allDays.flatMap(\.sessionLog).first { $0.id == shared.id }
        XCTAssertEqual(merged?.reflection?.mood, .meh)
    }

    /// Clearing an edit is itself a newer edit. The empty reflection is kept
    /// as a dated sync marker so an older answered copy cannot reappear.
    func testClearedReflectionWinsTheMerge() throws {
        let ended = Date().addingTimeInterval(-3600)
        let shared = entry(endingAt: ended)

        var oldAnswer = shared
        oldAnswer.reflection = SessionReflection(
            mood: .low,
            notes: "Old answer",
            savedAt: ended.addingTimeInterval(60)
        )
        let remote = StatsStore(persisted: false)
        var remoteDay = DailyStats(date: DailyStats.todayKey())
        remoteDay.sessionLog = [oldAnswer]
        remote.seed(days: [remoteDay])

        var cleared = shared
        cleared.reflection = SessionReflection(savedAt: ended.addingTimeInterval(120))
        let local = StatsStore(persisted: false)
        var localDay = DailyStats(date: DailyStats.todayKey())
        localDay.sessionLog = [cleared]
        local.seed(days: [localDay])

        local.merge(remoteData: try XCTUnwrap(remote.syncPayload()))

        let merged = local.allDays.flatMap(\.sessionLog).first { $0.id == shared.id }
        XCTAssertTrue(merged?.reflection?.isEmpty == true)
    }

    // MARK: - Presentation

    func testTimeRangeStatesAmPmOnce() {
        let start = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
        let end = Calendar.current.date(bySettingHour: 9, minute: 15, second: 0, of: Date())!
        XCTAssertEqual(SessionReflectionSheet.rangeLabel(from: start, to: end), "9:00-9:15am")
    }

    /// Crossing noon means the halves differ, so both ends have to say which.
    func testTimeRangeStatesAmPmOnBothEndsAcrossNoon() {
        let start = Calendar.current.date(bySettingHour: 11, minute: 30, second: 0, of: Date())!
        let end = Calendar.current.date(bySettingHour: 12, minute: 15, second: 0, of: Date())!
        XCTAssertEqual(SessionReflectionSheet.rangeLabel(from: start, to: end), "11:30am-12:15pm")
    }

    /// Anything typed into a search field that isn't a known option must
    /// survive the save, after the known options in their canonical order.
    func testOrderedAnswersKeepCustomEntries() {
        let picked: Set<String> = ["Tired", "Motivated", "Overwhelmed"]
        XCTAssertEqual(
            SessionReflectionSheet.ordered(picked, canonical: SessionReflection.feelingOptions),
            ["Tired", "Motivated", "Overwhelmed"]
        )
    }

    func testSummaryEntriesAreEarliestFirst() {
        let first = entry(endingAt: Date(timeIntervalSince1970: 100))
        let second = entry(endingAt: Date(timeIntervalSince1970: 200))
        let third = entry(endingAt: Date(timeIntervalSince1970: 300))

        XCTAssertEqual(
            DaySummary.chronological([third, first, second]).map(\.id),
            [first.id, second.id, third.id]
        )
    }

    /// Ordering follows the time each row shows, which is when it started. A
    /// note written during a long session belongs after that session began,
    /// not after it ended.
    func testANoteSortsByWhenItWasWrittenNotWhenTheSessionEnded() {
        let start = Date(timeIntervalSince1970: 0)
        let longSession = SessionEntry(
            id: UUID(), category: "focus", durationSeconds: 7200,
            startDate: start, endDate: start.addingTimeInterval(7200)
        )
        let note = SessionEntry.note(
            reflection: SessionReflection(notes: "mid-session thought"),
            at: start.addingTimeInterval(3600)
        )

        XCTAssertEqual(
            DaySummary.chronological([note, longSession]).map(\.id),
            [longSession.id, note.id]
        )
    }

    @MainActor
    func testEditingSummaryPrefillsItsReflection() {
        let state = AppState(
            statsStore: StatsStore(persisted: false),
            habitStore: HabitStore(persisted: false),
            sleepStore: SleepStore(persisted: false),
            sessionTypeStore: SessionTypeStore(persisted: false)
        )
        var reflected = entry()
        reflected.reflection = SessionReflection(
            mood: .great,
            feelings: ["Motivated", "Energized"],
            health: ["Hungry"],
            notes: "Good momentum"
        )

        state.editReflection(for: reflected)

        XCTAssertTrue(state.pendingReflection?.isEditingSummary == true)
        XCTAssertEqual(state.pendingReflection?.entryId, reflected.id)
        XCTAssertEqual(state.pendingReflection?.initialReflection, reflected.reflection)
    }

    @MainActor
    func testSavingAnEmptyEditClearsTheExistingReflection() {
        let stats = StatsStore(persisted: false)
        var reflected = entry()
        reflected.reflection = SessionReflection(mood: .meh, notes: "Remove me")
        var today = DailyStats.empty()
        today.sessionLog = [reflected]
        stats.seed(days: [today])
        let state = AppState(
            statsStore: stats,
            habitStore: HabitStore(persisted: false),
            sleepStore: SleepStore(persisted: false),
            sessionTypeStore: SessionTypeStore(persisted: false)
        )

        state.editReflection(for: reflected)
        state.saveReflection(SessionReflection())

        XCTAssertTrue(stats.today.sessionLog.first?.reflection?.isEmpty == true)
        XCTAssertNil(state.pendingReflection)
    }
}

/// The per-type switch for the post-session prompt: that it defaults on, that
/// it survives a decode from before it existed, and that switching it off
/// silences the prompt without hiding the form or dropping the session.
@MainActor
final class ReflectionPromptOptOutTests: XCTestCase {

    /// A session is restored from this key on launch, which is how these
    /// tests get one that has already been running — `recordSession` drops
    /// anything under two minutes, and a dropped session is never asked about
    /// either way. Same approach as the session-restore tests.
    private let activeSessionKey = "cadence.activeSession"

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: activeSessionKey)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: activeSessionKey)
        super.tearDown()
    }

    /// An AppState with a `typeId` session already ten minutes in.
    private func stateRunning(_ typeId: String, silenced: Bool = false) -> AppState {
        let running = Session(typeId: typeId, mode: typeId == "focus" ? .focus : .break,
                              totalDuration: 45 * 60,
                              startDate: Date().addingTimeInterval(-10 * 60),
                              targetEndDate: Date().addingTimeInterval(35 * 60))
        UserDefaults.standard.set(try! JSONEncoder().encode(running), forKey: activeSessionKey)

        let types = SessionTypeStore(persisted: false)
        if silenced, var config = types.config(for: typeId) {
            config.reflectionEnabled = false
            types.update(config)
        }
        return AppState(statsStore: StatsStore(persisted: false),
                        habitStore: HabitStore(persisted: false),
                        sleepStore: SleepStore(persisted: false),
                        sessionTypeStore: types,
                        preferences: PreferencesStore(persisted: false))
    }

    func testEveryShippedTypeAsksByDefault() {
        for type in SessionTypeConfig.defaultTypes {
            XCTAssertTrue(type.reflectionEnabled, "\(type.name) should ask by default")
        }
    }

    /// A type saved before the switch existed was being asked about, so it has
    /// to keep being asked about — upgrading must not silence anything.
    func testATypeSavedBeforeTheSwitchExistedStillAsks() throws {
        let json = """
        {"id":"focus","name":"Focus","icon":"cursorarrow","colorName":"orange",
         "mode":"focus","sitStandEnabled":true,"dailyGoalMinutes":300,"sortOrder":0}
        """
        let decoded = try JSONDecoder().decode(SessionTypeConfig.self, from: Data(json.utf8))
        XCTAssertTrue(decoded.reflectionEnabled)
    }

    func testEndingASessionOfAnAskingTypePutsThePromptUp() throws {
        let state = stateRunning("focus")
        XCTAssertNotNil(state.activeSession, "the session should have restored")
        state.endSession()
        XCTAssertEqual(state.pendingReflection?.typeId, "focus")
    }

    func testEndingASessionOfASilencedTypeDoesNot() {
        let state = stateRunning("focus", silenced: true)
        state.endSession()
        XCTAssertNil(state.pendingReflection)
    }

    /// The switch is about the prompt, not about whether the time counts.
    func testASilencedTypeStillRecordsItsSession() {
        let state = stateRunning("focus", silenced: true)
        state.endSession()
        XCTAssertEqual(state.statsStore.today.sessionLog.map(\.category), ["focus"])
    }

    /// And the form is still reachable by hand, which is what makes the switch
    /// safe to flip: a Meeting you don't normally write up can still be
    /// written up on the day one is worth a note.
    func testTheFormStillOpensFromTheDayListForASilencedType() throws {
        let state = stateRunning("focus", silenced: true)
        state.endSession()
        let entry = try XCTUnwrap(state.statsStore.today.sessionLog.first)
        state.editReflection(for: entry)
        XCTAssertEqual(state.pendingReflection?.entryId, entry.id)
    }

    /// Switching away ends the outgoing session as surely as End does, so it
    /// has to respect the same switch.
    func testSwitchingAwayFromASilencedTypeDoesNotPrompt() {
        let state = stateRunning("focus", silenced: true)
        state.selectedTypeId = "break"
        state.selectPreset(10)
        state.startSession()
        XCTAssertNil(state.pendingReflection)
        XCTAssertEqual(state.activeSession?.typeId, "break")
    }

    func testSwitchingAwayFromAnAskingTypeStillPrompts() {
        let state = stateRunning("focus")
        state.selectedTypeId = "break"
        state.selectPreset(10)
        state.startSession()
        XCTAssertEqual(state.pendingReflection?.typeId, "focus")
    }

    func testTheSwitchSurvivesAnEncodeAndDecodeRound() throws {
        var type = SessionTypeConfig.defaultTypes[0]
        type.reflectionEnabled = false
        let decoded = try JSONDecoder().decode(
            SessionTypeConfig.self, from: JSONEncoder().encode(type)
        )
        XCTAssertFalse(decoded.reflectionEnabled)
        XCTAssertEqual(decoded, type)
    }
}

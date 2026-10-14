import XCTest
@testable import Cadence

/// One device runs the day at a time: it claims it by starting the day or a
/// session, or with Take over, and lets go when a newer claim arrives. The
/// other device's records are made by hand here — one process has one
/// `DeviceIdentity`.
@MainActor
final class DayControlTests: XCTestCase {

    private let otherDevice = "other-device"

    private func makeState(runsDay: Bool = true) -> AppState {
        let preferences = PreferencesStore(persisted: false)
        preferences.runsDayHere = runsDay
        return AppState(statsStore: StatsStore(persisted: false),
                        habitStore: HabitStore(persisted: false),
                        sleepStore: SleepStore(persisted: false),
                        sessionTypeStore: SessionTypeStore(persisted: false),
                        preferences: preferences,
                        syncService: SyncService(transport: FakeTransport()))
    }

    private func published(_ state: AppState) throws -> LiveDay {
        try JSONDecoder().decode(LiveDay.self, from: XCTUnwrap(state.syncService.payload(for: SyncService.Key.live)))
    }

    private func claim(at: Date, active: Session? = nil, adoptedStart: Date? = nil,
                       blocks: [PlannedBlock] = []) throws -> Data {
        try LiveDay.encoder.encode(LiveDay(
            dayKey: DayRows.key(for: Date()), blocks: blocks, active: active,
            controllerId: otherDevice, controllerKind: .phone, claimedAt: at, adoptedStart: adoptedStart))
    }

    private func startFocus(_ state: AppState, minutes: Int = 45) {
        state.selectedTypeId = "focus"
        state.selectPreset(minutes)
        state.startSession(startingAt: Date().addingTimeInterval(-10 * 60))
    }

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: "cadence.activeSession")
        UserDefaults.standard.removeObject(forKey: AppState.remoteLiveKey)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: "cadence.activeSession")
        UserDefaults.standard.removeObject(forKey: AppState.remoteLiveKey)
        super.tearDown()
    }

    // MARK: - Claiming

    func testStartingASessionClaimsTheDay() throws {
        let state = makeState()
        startFocus(state)

        let live = try published(state)
        XCTAssertEqual(live.controllerId, DeviceIdentity.id)
        XCTAssertEqual(live.controllerKind, .current)
        XCTAssertNotNil(live.claimedAt)
        XCTAssertNotNil(live.posture, "the next device to take over carries on with the same phase")
        XCTAssertTrue(state.holdsDay())
    }

    func testADeviceThatDoesntRunTheDayNeverClaimsIt() {
        let phone = makeState(runsDay: false)
        startFocus(phone)
        XCTAssertNil(phone.syncService.payload(for: SyncService.Key.live),
                     "a phone only looking at the Mac's day keeps its session to itself")
        XCTAssertNil(phone.dayClaim)
    }

    // MARK: - Letting go

    func testANewerClaimTakesTheDayAndTheSessionItAdopted() throws {
        let mac = makeState()
        startFocus(mac)
        let session = try XCTUnwrap(mac.activeSession)

        mac.receiveLiveDay(try claim(at: Date(), active: session, adoptedStart: session.startDate))

        XCTAssertNil(mac.activeSession)
        XCTAssertFalse(mac.holdsDay())
        XCTAssertEqual(mac.dayHolderName(), "iPhone")
        XCTAssertEqual(mac.remoteSession()?.startDate, session.startDate, "now shown as running elsewhere")
        XCTAssertTrue(mac.statsStore.today.sessionLog.isEmpty,
                      "the device that took it over logs it — logging here too would count it twice")
        XCTAssertFalse(mac.sitStandManager.isActive)
    }

    func testASessionNotTakenOverIsLoggedUpToTheClaim() throws {
        let mac = makeState()
        startFocus(mac)

        let other = Session(typeId: "break", mode: .break, durationSeconds: 10 * 60)
        mac.receiveLiveDay(try claim(at: Date(), active: other))

        XCTAssertNil(mac.activeSession)
        XCTAssertEqual(mac.statsStore.today.sessionLog.map(\.category), ["focus"])
    }

    func testASessionLoggedOnLettingGoIsUploaded() throws {
        // The claim arrives while sync is applying another device's change,
        // which used to swallow the push that should carry this session.
        let transport = FakeTransport()
        let preferences = PreferencesStore(persisted: false)
        preferences.runsDayHere = true
        let mac = AppState(statsStore: StatsStore(persisted: false),
                           habitStore: HabitStore(persisted: false),
                           sleepStore: SleepStore(persisted: false),
                           sessionTypeStore: SessionTypeStore(persisted: false),
                           preferences: preferences,
                           syncService: SyncService(transport: transport))
        startFocus(mac)
        transport.storage[SyncService.Key.sessions] = nil

        let other = Session(typeId: "break", mode: .break, durationSeconds: 10 * 60)
        transport.deliver([SyncService.Key.live: try claim(at: Date(), active: other)])
        XCTAssertEqual(mac.statsStore.today.sessionLog.map(\.category), ["focus"])

        let uploaded = expectation(description: "session uploaded")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { uploaded.fulfill() }
        wait(for: [uploaded], timeout: 4.0)

        let phone = StatsStore(persisted: false)
        phone.merge(remoteData: try XCTUnwrap(transport.storage[SyncService.Key.sessions]))
        XCTAssertEqual(phone.today.sessionLog.map(\.category), ["focus"])
    }

    func testAnOlderClaimDoesntTakeTheDay() throws {
        let mac = makeState()
        startFocus(mac)
        mac.receiveLiveDay(try claim(at: Date().addingTimeInterval(-60 * 60)))

        XCTAssertNotNil(mac.activeSession)
        XCTAssertTrue(mac.holdsDay())
        XCTAssertNil(mac.remoteSession())
    }

    func testAFollowerPublishesNothing() throws {
        let mac = makeState()
        startFocus(mac)
        let session = try XCTUnwrap(mac.activeSession)
        let theirs = try claim(at: Date(), active: session, adoptedStart: session.startDate)
        mac.receiveLiveDay(theirs)
        mac.refreshPlan()

        XCTAssertEqual(mac.syncService.payload(for: SyncService.Key.live), theirs,
                       "a retry after a conflict must send the record that took the day, not this one's")
    }

    // MARK: - Taking over

    func testTakeOverAdoptsTheSessionAndItsPosture() throws {
        let phone = makeState()
        let start = Date().addingTimeInterval(-20 * 60)
        let session = Session(typeId: "focus", mode: .focus, totalDuration: 50 * 60,
                              startDate: start, targetEndDate: start.addingTimeInterval(50 * 60))
        var posture = PostureState.fresh()
        posture.phase = .stand
        posture.anchor = Date().addingTimeInterval(-5 * 60)
        posture.sittingBefore = 15 * 60
        let record = LiveDay(dayKey: DayRows.key(for: Date()), blocks: [], active: session,
                             controllerId: otherDevice, controllerKind: .mac,
                             claimedAt: Date().addingTimeInterval(-60), posture: posture)
        phone.receiveLiveDay(try LiveDay.encoder.encode(record))
        XCTAssertTrue(phone.canTakeOverDay())
        XCTAssertEqual(phone.dayHolderName(), "Mac")

        phone.takeOverDay()

        XCTAssertEqual(phone.activeSession, session, "the same session, start and end, not a new one")
        XCTAssertTrue(phone.holdsDay())
        XCTAssertEqual(phone.sitStandManager.currentPhase, .stand, "carries on standing")
        XCTAssertGreaterThanOrEqual(phone.sitStandManager.currentPhaseElapsed, 5 * 60 - 1)
        let published = try published(phone)
        XCTAssertEqual(published.adoptedStart, start)
        XCTAssertEqual(published.active, session)
        XCTAssertTrue(phone.statsStore.today.sessionLog.isEmpty)

        phone.endSession()
        XCTAssertEqual(phone.statsStore.today.sessionLog.count, 1, "logged once, by the device that ended it")
    }

    func testStartingASessionTakesOverAndSwitchesOutOfTheOtherOne() throws {
        let phone = makeState()
        let start = Date().addingTimeInterval(-30 * 60)
        let session = Session(typeId: "focus", mode: .focus, totalDuration: 45 * 60,
                              startDate: start, targetEndDate: start.addingTimeInterval(45 * 60))
        phone.receiveLiveDay(try claim(at: Date().addingTimeInterval(-60), active: session))

        phone.selectedTypeId = "break"
        phone.selectPreset(10)
        phone.startSession()

        XCTAssertEqual(phone.activeSession?.typeId, "break")
        XCTAssertEqual(phone.statsStore.today.sessionLog.map(\.category), ["focus"],
                       "the session taken over is logged as switched out of, here")
        XCTAssertEqual(try published(phone).adoptedStart, start,
                       "so the device that had it knows not to log it as well")
    }

    func testNoTakeOverWhereTheDayIsntRun() throws {
        let phone = makeState(runsDay: false)
        let session = Session(typeId: "focus", mode: .focus, durationSeconds: 45 * 60)
        phone.receiveLiveDay(try claim(at: Date(), active: session))
        XCTAssertFalse(phone.canTakeOverDay())
        XCTAssertEqual(phone.remoteSession()?.typeId, "focus", "still shown, as it always was")
    }

    func testAReleaseStillTakesBackTheSessionItTookOver() throws {
        let mac = makeState()
        startFocus(mac)
        let session = try XCTUnwrap(mac.activeSession)
        mac.receiveLiveDay(try LiveDay.encoder.encode(LiveDay(
            dayKey: DayRows.key(for: Date()), blocks: [], active: nil,
            controllerId: otherDevice, controllerKind: .phone, claimedAt: Date(),
            adoptedStart: session.startDate, released: true)))

        XCTAssertNil(mac.activeSession, "the phone has it, and logs it")
        XCTAssertTrue(mac.statsStore.today.sessionLog.isEmpty)
        XCTAssertTrue(mac.holdsDay(), "and the day is the Mac's again, unasked")
        XCTAssertNil(mac.remoteSession())
    }

    func testTakeOverKeepsThePinsMadeOnTheOtherDevice() throws {
        let phone = makeState()
        let pinned = Date().addingTimeInterval(3600)
        let session = Session(typeId: "focus", mode: .focus, durationSeconds: 45 * 60)
        phone.receiveLiveDay(try LiveDay.encoder.encode(LiveDay(
            dayKey: DayRows.key(for: Date()), blocks: [], active: session,
            controllerId: otherDevice, controllerKind: .mac, claimedAt: Date().addingTimeInterval(-60),
            pins: ["lunch": pinned])))
        phone.takeOverDay()
        XCTAssertEqual(try published(phone).pins, ["lunch": pinned])
    }

    func testATakeOverBeatsTheClaimItTookFromWhateverTheClock() throws {
        let phone = makeState()
        let session = Session(typeId: "focus", mode: .focus, durationSeconds: 45 * 60)
        // The Mac's clock runs five minutes ahead of the phone's.
        let ahead = Date().addingTimeInterval(5 * 60)
        phone.receiveLiveDay(try claim(at: ahead, active: session))
        phone.takeOverDay()
        let claimed = try XCTUnwrap(try published(phone).claimedAt)
        XCTAssertGreaterThan(claimed, ahead)
    }

    func testASessionAlreadyLoggedElsewhereIsntLoggedAgain() throws {
        let phone = makeState()
        startFocus(phone)
        let session = try XCTUnwrap(phone.activeSession)
        _ = phone.statsStore.recordFocusSession(durationSeconds: 600, standingSeconds: 0,
                                                typeId: "focus", startDate: session.startDate)
        phone.endSession()
        XCTAssertEqual(phone.statsStore.today.sessionLog.count, 1)
    }

    func testReleasingTheDayHandsItBack() throws {
        let phone = makeState()
        startFocus(phone)
        // Turning the phone's switch off hands the day back.
        phone.preferences.runsDayHere = false

        let released = try published(phone)
        XCTAssertEqual(released.released, true, "nobody holds it now, so the Mac runs it without being asked")
        XCTAssertNotNil(released.claimedAt, "still a claim, so a Mac that missed the takeover lets go of it")
        XCTAssertNil(phone.dayClaim)
    }
}

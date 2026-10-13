import XCTest
@testable import Cadence

/// The Mac's day on the phone: published by the Mac, shown — never adopted —
/// by the phone.
@MainActor
final class LiveDayTests: XCTestCase {

    private func makeState(_ transport: FakeTransport) -> AppState {
        AppState(statsStore: StatsStore(persisted: false),
                 habitStore: HabitStore(persisted: false),
                 sleepStore: SleepStore(persisted: false),
                 sessionTypeStore: SessionTypeStore(persisted: false),
                 syncService: SyncService(transport: transport))
    }

    private func encoded(_ live: LiveDay) throws -> Data {
        try LiveDay.encoder.encode(live)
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

    func testTheMacPublishesTheSessionItIsRunning() throws {
        let transport = FakeTransport()
        let mac = makeState(transport)
        mac.selectedTypeId = "focus"
        mac.selectPreset(45)
        mac.startSession()

        let data = try XCTUnwrap(mac.syncService.payload(for: SyncService.Key.live))
        let live = try JSONDecoder().decode(LiveDay.self, from: data)
        XCTAssertEqual(live.active?.typeId, "focus")
        XCTAssertEqual(live.dayKey, DayRows.key(for: Date()))

        mac.endSession()
        let after = try JSONDecoder().decode(
            LiveDay.self, from: XCTUnwrap(mac.syncService.payload(for: SyncService.Key.live)))
        XCTAssertNil(after.active, "ending the session has to clear it on the phone too")
    }

    func testTheLiveDayIsTrackedButNotAStore() {
        XCTAssertTrue(SyncService.Key.tracked.contains(SyncService.Key.live))
        XCTAssertFalse(SyncService.Key.all.contains(SyncService.Key.live))
    }

    func testAnArrivingLiveDayIsHandedOver() throws {
        let transport = FakeTransport()
        let sync = SyncService(transport: transport)
        sync.attach(habitStore: HabitStore(persisted: false), sleepStore: SleepStore(persisted: false),
                    statsStore: StatsStore(persisted: false))
        var received: Data?
        sync.onLiveDay = { received = $0 }

        let live = LiveDay(dayKey: DayRows.key(for: Date()), blocks: [], active: nil)
        transport.deliver([SyncService.Key.live: try encoded(live)])
        XCTAssertNotNil(received)
    }

    func testTheMacsSessionShowsAsRunningElsewhere() throws {
        let phone = makeState(FakeTransport())
        let session = Session(typeId: "focus", mode: .focus, totalDuration: 45 * 60,
                              startDate: Date().addingTimeInterval(-10 * 60),
                              targetEndDate: Date().addingTimeInterval(35 * 60))
        phone.receiveLiveDay(try encoded(LiveDay(dayKey: DayRows.key(for: Date()), blocks: [], active: session)))

        XCTAssertNil(phone.activeSession, "the phone must never adopt the Mac's session")
        XCTAssertEqual(phone.remoteSession()?.typeId, "focus")
        XCTAssertEqual(phone.liveSession()?.typeId, "focus")
    }

    func testThePhonesOwnSessionComesFirst() throws {
        let phone = makeState(FakeTransport())
        let macSession = Session(typeId: "focus", mode: .focus, durationSeconds: 45 * 60)
        phone.receiveLiveDay(try encoded(LiveDay(dayKey: DayRows.key(for: Date()), blocks: [], active: macSession)))
        phone.selectedTypeId = "break"
        phone.selectPreset(10)
        phone.startSession()

        XCTAssertNil(phone.remoteSession())
        XCTAssertEqual(phone.liveSession()?.typeId, "break")
    }

    func testYesterdaysLiveDayShowsNothing() throws {
        let phone = makeState(FakeTransport())
        let yesterday = Date().addingTimeInterval(-24 * 60 * 60)
        let session = Session(typeId: "focus", mode: .focus, totalDuration: 45 * 60,
                              startDate: yesterday, targetEndDate: yesterday.addingTimeInterval(45 * 60))
        phone.receiveLiveDay(try encoded(LiveDay(dayKey: DayRows.key(for: yesterday), blocks: [], active: session)))
        XCTAssertNil(phone.remoteSession())
    }

    func testASessionLongPastItsEndIsLetGo() throws {
        let phone = makeState(FakeTransport())
        let now = Calendar.current.startOfDay(for: Date()).addingTimeInterval(20 * 60 * 60)
        let session = Session(typeId: "focus", mode: .focus, totalDuration: 30 * 60,
                              startDate: now.addingTimeInterval(-4 * 60 * 60),
                              targetEndDate: now.addingTimeInterval(-3.5 * 60 * 60))
        phone.receiveLiveDay(try encoded(LiveDay(dayKey: DayRows.key(for: now), blocks: [], active: session)))
        XCTAssertNil(phone.remoteSession(now: now), "hours into overtime, it was left running")
        XCTAssertNotNil(phone.remoteSession(now: session.targetEndDate.addingTimeInterval(10 * 60)),
                        "a few minutes over is still a session being worked through")
    }

    func testTheSameDayIsOnlyPublishedOnce() {
        let transport = FakeTransport()
        let sync = SyncService(transport: transport)
        let live = LiveDay(dayKey: "2026-10-13", blocks: [], active: nil)
        sync.publishLive(live)
        let first = sync.payload(for: SyncService.Key.live)
        sync.publishLive(live)
        XCTAssertEqual(sync.payload(for: SyncService.Key.live), first)
        RunLoop.main.run(until: Date().addingTimeInterval(1.3))
        XCTAssertEqual(transport.storage[SyncService.Key.live], first)
        XCTAssertEqual(transport.synchronizeCount, 1, "an unchanged day mustn't be sent again")
    }
}

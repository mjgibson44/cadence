import XCTest
@testable import Cadence

/// A transport standing in for iCloud: same contract, in memory, so the
/// two-device orchestration can be tested without an account or network.
final class FakeTransport: SyncTransport {
    var onExternalChange: (([String]) -> Void)?
    var trackedKeys: [String] = []
    var storage: [String: Data] = [:]
    var synchronizeCount = 0

    func data(forKey key: String) -> Data? { storage[key] }
    func set(_ data: Data, forKey key: String) { storage[key] = data }
    func synchronize() { synchronizeCount += 1 }
    /// Records that SyncService asked for a read — the CloudKit bug was that
    /// nothing ever did.
    var refreshCount = 0
    func refresh() { refreshCount += 1 }
    func deleteAll() { storage.removeAll() }

    /// Simulates the other device having pushed, then iCloud notifying us.
    func deliver(_ storage: [String: Data]) {
        for (key, value) in storage { self.storage[key] = value }
        onExternalChange?(Array(storage.keys))
    }
}

@MainActor
final class SyncServiceTests: XCTestCase {

    /// One simulated device: its own stores, sharing a transport.
    private struct Device {
        let habits: HabitStore
        let sleep: SleepStore
        let stats: StatsStore
        let sync: SyncService

        init(transport: SyncTransport) {
            habits = HabitStore(persisted: false)
            sleep = SleepStore(persisted: false)
            stats = StatsStore(persisted: false)
            sync = SyncService(transport: transport)
            sync.attach(habitStore: habits, sleepStore: sleep, statsStore: stats)
        }
    }

    func testSyncAsksTheTransportToRead() {
        let transport = FakeTransport()
        let device = Device(transport: transport)
        let before = transport.refreshCount
        device.sync.sync()
        XCTAssertGreaterThan(transport.refreshCount, before,
                             "sync must ask the transport to fetch, not just read its cache")
    }

    func testAttachPrimesTrackedKeysBeforeReading() {
        // CloudKit fetches by record id, so an empty key list means it fetches
        // nothing — which is exactly how it ended up upload-only.
        let transport = FakeTransport()
        _ = Device(transport: transport)
        XCTAssertFalse(transport.trackedKeys.isEmpty)
        XCTAssertTrue(transport.trackedKeys.contains(SyncService.Key.habits))
    }

    func testPushUploadsAllThreeStores() {
        let transport = FakeTransport()
        let device = Device(transport: transport)
        device.habits.add(name: "Steps")
        device.sync.push()
        XCTAssertNotNil(transport.storage[SyncService.Key.habits])
        XCTAssertNotNil(transport.storage[SyncService.Key.sleep])
        XCTAssertNotNil(transport.storage[SyncService.Key.sessions])
        XCTAssertEqual(transport.synchronizeCount, 1)
    }

    func testHabitCreatedOnOneDeviceArrivesOnTheOther() {
        let mac = FakeTransport()
        let phone = FakeTransport()
        let deviceA = Device(transport: mac)
        let deviceB = Device(transport: phone)

        deviceA.habits.add(name: "Stretch")
        deviceA.sync.push()

        phone.deliver(mac.storage)
        XCTAssertEqual(deviceB.habits.habits.map(\.name), ["Stretch"])
    }

    func testTickOnPhoneAppearsOnMac() {
        let mac = FakeTransport()
        let phone = FakeTransport()
        let macDevice = Device(transport: mac)
        let phoneDevice = Device(transport: phone)

        // Both start from the same habit.
        let id = macDevice.habits.add(name: "Water")
        macDevice.sync.push()
        phone.deliver(mac.storage)

        let key = DayRows.key(for: Date())
        phoneDevice.habits.setCompleted(true, habitId: id, on: key)
        phoneDevice.sync.push()
        mac.deliver(phone.storage)

        XCTAssertTrue(macDevice.habits.isCompleted(id, on: key))
    }

    func testUntickPropagatesRatherThanBeingResurrected() {
        // The tombstone case: the Mac still thinks it's ticked; the phone's
        // newer untick must win, not the Mac's stale true.
        let mac = FakeTransport()
        let phone = FakeTransport()
        let macDevice = Device(transport: mac)
        let phoneDevice = Device(transport: phone)

        let id = macDevice.habits.add(name: "Journal")
        let key = DayRows.key(for: Date())
        macDevice.habits.setCompleted(true, habitId: id, on: key)
        macDevice.sync.push()
        phone.deliver(mac.storage)
        XCTAssertTrue(phoneDevice.habits.isCompleted(id, on: key))

        phoneDevice.habits.setCompleted(false, habitId: id, on: key)
        phoneDevice.sync.push()
        mac.deliver(phone.storage)

        XCTAssertFalse(macDevice.habits.isCompleted(id, on: key),
                       "the newer untick must survive the merge")
    }

    func testCloudKitFallbackRewiresPublishingAndMerging() {
        // When CloudKit fails mid-launch, SyncService swaps the transport in
        // place. Everything attach() wired must follow the swap: local edits
        // publish through the replacement, remote changes arriving there
        // still merge, and the abandoned transport stops receiving edits.
        let cloud = FakeTransport()
        let device = Device(transport: cloud)
        let kvs = FakeTransport()
        device.sync.fallBack(to: kvs)

        XCTAssertFalse(kvs.trackedKeys.isEmpty,
                       "the replacement must inherit the key list or it can't fetch")

        device.habits.add(name: "Stretch")
        device.sync.push()
        XCTAssertNotNil(kvs.storage[SyncService.Key.habits])
        XCTAssertNil(cloud.storage[SyncService.Key.habits],
                     "edits must stop flowing to the abandoned transport")

        let other = FakeTransport()
        let otherDevice = Device(transport: other)
        otherDevice.habits.add(name: "Read")
        otherDevice.sync.push()
        kvs.deliver(other.storage)
        XCTAssertTrue(device.habits.habits.contains { $0.name == "Read" },
                      "changes arriving on the replacement must still merge")
    }

    func testSleepEnteredOnPhoneArrivesOnMac() {
        let mac = FakeTransport()
        let phone = FakeTransport()
        let macDevice = Device(transport: mac)
        let phoneDevice = Device(transport: phone)

        let key = DayRows.key(for: Date())
        phoneDevice.sleep.setEntry(SleepEntry(dateKey: key, bedMinutes: -150, wakeMinutes: 420))
        phoneDevice.sync.push()
        mac.deliver(phone.storage)

        XCTAssertEqual(macDevice.sleep.entry(for: key)?.wakeMinutes, 420)
    }

    func testSessionsFromBothDevicesSurvive() {
        let mac = FakeTransport()
        let phone = FakeTransport()
        let macDevice = Device(transport: mac)
        let phoneDevice = Device(transport: phone)
        let calendar = Calendar.current
        let dateKey = DayRows.key(for: Date())

        func day(_ hour: Int) -> DailyStats {
            let start = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: Date())!
            var stats = DailyStats(date: dateKey)
            stats.sessionLog = [SessionEntry(id: UUID(), category: "focus", durationSeconds: 1800,
                                            startDate: start, endDate: start.addingTimeInterval(1800))]
            return stats
        }
        macDevice.stats.seed(days: [day(9)])
        phoneDevice.stats.seed(days: [day(15)])

        phoneDevice.sync.push()
        mac.deliver(phone.storage)

        XCTAssertEqual(macDevice.stats.allDays.first { $0.date == dateKey }?.sessionLog.count, 2,
                       "sessions must union across devices, not overwrite")
    }

    func testRepeatedSyncConverges() {
        // Push/pull in a loop must settle, not oscillate or duplicate.
        let shared = FakeTransport()
        let deviceA = Device(transport: shared)
        let deviceB = Device(transport: shared)

        deviceA.habits.add(name: "Read")
        for _ in 0..<3 {
            deviceA.sync.sync()
            deviceB.sync.sync()
        }
        XCTAssertEqual(deviceA.habits.habits.count, 1)
        XCTAssertEqual(deviceB.habits.habits.count, 1)
    }

    func testLocalEditIsNotClobberedByItsOwnEcho() {
        // iCloud echoes our own write back as an "external change"; applying it
        // must be a no-op rather than reverting newer local edits.
        let transport = FakeTransport()
        let device = Device(transport: transport)
        let id = device.habits.add(name: "Steps")
        device.sync.push()

        let echo = transport.storage
        var edited = device.habits.habits.first { $0.id == id }!
        edited.name = "Steps 10k"
        device.habits.update(edited)
        transport.deliver(echo)

        XCTAssertEqual(device.habits.habits.first?.name, "Steps 10k")
    }
}

/// Each device runs its own session. Only what's logged — and habits, sleep,
/// entries and the rest — crosses between them; the running timer and its
/// sit/stand clock don't, since keeping two live timers agreeing proved more
/// trouble than it was worth.
@MainActor
final class SessionIndependenceTests: XCTestCase {

    private struct Device {
        let state: AppState
        let sync: SyncService

        init(transport: SyncTransport) {
            let sync = SyncService(transport: transport)
            self.sync = sync
            state = AppState(statsStore: StatsStore(persisted: false),
                             habitStore: HabitStore(persisted: false),
                             sleepStore: SleepStore(persisted: false),
                             sessionTypeStore: SessionTypeStore(persisted: false),
                             syncService: sync)
        }
    }

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: "cadence.activeSession")
        UserDefaults.standard.removeObject(forKey: AppState.postureKey)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: "cadence.activeSession")
        UserDefaults.standard.removeObject(forKey: AppState.postureKey)
        super.tearDown()
    }

    func testASessionStartedOnOneDeviceStaysOnIt() {
        let macT = FakeTransport(), phoneT = FakeTransport()
        let mac = Device(transport: macT), phone = Device(transport: phoneT)

        mac.state.selectedTypeId = "focus"
        mac.state.selectPreset(45)
        mac.state.startSession()
        phoneT.deliver(macT.storage)

        XCTAssertNotNil(mac.state.activeSession)
        XCTAssertNil(phone.state.activeSession)
        XCTAssertNil(macT.storage["cadence.sync.liveSession"])
        XCTAssertNil(macT.storage["cadence.sync.posture"])
    }

    /// What a session leaves behind still travels: the log entry.
    func testAFinishedSessionStillReachesTheOtherDevice() {
        let macT = FakeTransport(), phoneT = FakeTransport()
        let mac = Device(transport: macT), phone = Device(transport: phoneT)

        mac.state.selectedTypeId = "focus"
        mac.state.selectPreset(45)
        mac.state.startSession(startingAt: Date().addingTimeInterval(-20 * 60))
        mac.state.endSession()
        phoneT.deliver(macT.storage)

        XCTAssertTrue(phone.state.statsStore.today.sessionLog.contains { $0.category == "focus" })
        XCTAssertNil(phone.state.activeSession)
    }

    /// An older build still writing a live session doesn't put one on this
    /// device.
    func testAnOlderBuildsLiveSessionIsIgnored() throws {
        let transport = FakeTransport()
        let device = Device(transport: transport)
        let session = Session(typeId: "focus", mode: .focus, durationSeconds: 45 * 60)
        transport.deliver(["cadence.sync.liveSession": try JSONEncoder().encode(Mergeable(session))])
        XCTAssertNil(device.state.activeSession)
    }

    func testTheRunningSessionIsNotATrackedKey() {
        let transport = FakeTransport()
        _ = Device(transport: transport)
        XCTAssertFalse(transport.trackedKeys.contains("cadence.sync.liveSession"))
        XCTAssertFalse(transport.trackedKeys.contains("cadence.sync.posture"))
    }

    /// iOS suspends the app far more readily than macOS does, so the relaunch
    /// path is where the drift was most visible.
    func testRelaunchRestoresTheClockAlongWithTheSession() {
        let transport = FakeTransport()
        let session = Session(typeId: "focus", mode: .focus, totalDuration: 45 * 60,
                              startDate: Date().addingTimeInterval(-30 * 60),
                              targetEndDate: Date().addingTimeInterval(15 * 60))
        var posture = PostureState.fresh()
        posture.anchor = Date().addingTimeInterval(-30 * 60)
        UserDefaults.standard.set(try! JSONEncoder().encode(session),
                                  forKey: "cadence.activeSession")
        UserDefaults.standard.set(try! JSONEncoder().encode(posture),
                                  forKey: AppState.postureKey)

        let device = Device(transport: transport)

        XCTAssertNotNil(device.state.activeSession)
        XCTAssertTrue(device.state.sitStandManager.isActive)
        XCTAssertEqual(device.state.sitStandManager.phaseRemaining, 20 * 60, accuracy: 2,
                       "relaunching must resume the phase, not restart it")
    }
}

/// Local edits must publish themselves. Before this, a habit tick or sleep
/// edit only reached the other device on next launch.
@MainActor
final class LocalEditPublishingTests: XCTestCase {

    private func makeDevice(_ transport: SyncTransport) -> (HabitStore, SleepStore, StatsStore, SyncService) {
        let habits = HabitStore(persisted: false)
        let sleep = SleepStore(persisted: false)
        let stats = StatsStore(persisted: false)
        let sync = SyncService(transport: transport)
        sync.attach(habitStore: habits, sleepStore: sleep, statsStore: stats)
        return (habits, sleep, stats, sync)
    }

    func testTickingAHabitSchedulesAnUpload() {
        let transport = FakeTransport()
        let (habits, _, _, sync) = makeDevice(transport)
        let id = habits.add(name: "Steps")
        habits.setCompleted(true, habitId: id, on: DayRows.key(for: Date()))

        // The push is coalesced behind a timer; fire it directly.
        sync.push()
        XCTAssertNotNil(transport.storage[SyncService.Key.habits])
    }

    func testStarterTombstonesFromAMergeArePublished() {
        // The prune happens *inside* a merge, and `isApplyingRemote` suppresses
        // the store's own push callback — so without an explicit re-push the
        // tombstones stayed on one device and the other kept its duplicates.
        let established = HabitStore(persisted: false)
        established.add(name: "Stretch")

        let transport = FakeTransport()
        // `sync` must stay bound: the transport callback captures it weakly, so
        // letting it deallocate here would deliver nothing.
        let (habits, _, _, sync) = makeDevice(transport)
        withExtendedLifetime(sync) {
            habits.seedStarterHabits()
            XCTAssertEqual(habits.habits.count, HabitStore.starterHabits.count)

            transport.deliver([SyncService.Key.habits: established.syncPayload()!])
            XCTAssertEqual(habits.habits.map(\.name), ["Stretch"], "placeholders should be pruned")

            // The re-issued push is debounced; let the timer fire.
            let published = expectation(description: "tombstones uploaded")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { published.fulfill() }
            wait(for: [published], timeout: 4.0)

            established.merge(remoteData: transport.storage[SyncService.Key.habits]!)
            XCTAssertEqual(established.habits.map(\.name), ["Stretch"],
                           "the other device must receive the tombstones, not keep the starters")
        }
    }

    func testMergeThatOnlyAbsorbsRemoteDataDoesNotPushBack() {
        // Guards the loop: if every merge re-pushed, two devices would trade
        // uploads forever.
        let other = HabitStore(persisted: false)
        other.add(name: "Stretch")

        let transport = FakeTransport()
        let (habits, _, _, sync) = makeDevice(transport)
        withExtendedLifetime(sync) {
            transport.deliver([SyncService.Key.habits: other.syncPayload()!])
            XCTAssertEqual(habits.habits.map(\.name), ["Stretch"])

            // Same payload again: nothing changes locally, so nothing to publish.
            XCTAssertFalse(habits.merge(remoteData: other.syncPayload()!))
        }
    }

    func testSessionsMergeSaysWhenTheArrivingCopyIsMissingSomething() {
        let mac = StatsStore(persisted: false)
        let phone = StatsStore(persisted: false)
        mac.recordFocusSession(durationSeconds: 1800, standingSeconds: 0, typeId: "focus",
                               startDate: Date().addingTimeInterval(-3600))
        phone.recordBreakSession(durationSeconds: 300, typeId: "break",
                                 startDate: Date().addingTimeInterval(-600))

        XCTAssertTrue(mac.merge(remoteData: phone.syncPayload()!),
                      "the Mac holds a session the phone's copy lacks — it has to go back up")
        XCTAssertFalse(phone.merge(remoteData: mac.syncPayload()!),
                       "the Mac's copy now has everything the phone does: nothing to send back")
        XCTAssertFalse(mac.merge(remoteData: mac.syncPayload()!))
    }

    /// A day holding each session several times over under different ids,
    /// as some August 2026 days did, plus one session that is merely close.
    private func duplicatedDay(copies: Int) -> DailyStats {
        let start = Calendar.current.startOfDay(for: Date()).addingTimeInterval(8 * 3600)
        var day = DailyStats(date: DayRows.key(for: start))
        for _ in 0..<copies {
            day.sessionLog.append(SessionEntry(id: UUID(), category: "move", durationSeconds: 1500,
                                               startDate: start, endDate: start.addingTimeInterval(1500)))
            day.sessionLog.append(SessionEntry.note(reflection: SessionReflection(notes: "Lunch"),
                                                    at: start.addingTimeInterval(3600)))
        }
        // Same type and start but a different length: a real, separate session.
        day.sessionLog.append(SessionEntry(id: UUID(), category: "move", durationSeconds: 600,
                                           startDate: start, endDate: start.addingTimeInterval(600)))
        return day
    }

    func testDuplicateSessionsAreBuriedDownToOne() {
        let stats = StatsStore(persisted: false)
        var day = duplicatedDay(copies: 10)
        day.sessionLog[4].reflection = SessionReflection(notes: "Felt good")
        stats.seed(days: [day])

        XCTAssertEqual(stats.removeDuplicateSessions(), 18)
        let log = stats.allDays[0].sessionLog
        XCTAssertEqual(log.count, 3)
        XCTAssertEqual(log.filter { $0.category == "move" }.map(\.durationSeconds).sorted(), [600, 1500])
        XCTAssertEqual(log.first { $0.durationSeconds == 1500 }?.reflection?.notes, "Felt good",
                       "the copy someone wrote about is the one kept")
        XCTAssertEqual(stats.removeDuplicateSessions(), 0)

        // The copies leave as tombstones, or the other device's would come back.
        let records = stats.sessionRecords().sessions
        XCTAssertEqual(records.values.filter(\.isDeleted).count, 18)
    }

    func testTwoDevicesDeduplicatingKeepTheSameCopy() {
        let day = duplicatedDay(copies: 4)
        let mac = StatsStore(persisted: false)
        let phone = StatsStore(persisted: false)
        mac.seed(days: [day])
        phone.seed(days: [day])
        mac.removeDuplicateSessions()
        phone.removeDuplicateSessions()

        mac.merge(remoteData: phone.syncPayload()!)
        XCTAssertEqual(mac.allDays.first { $0.date == day.date }?.sessionLog.count, 3,
                       "each device burying a different survivor would have left nothing")
    }

    func testDuplicatesArrivingBySyncAreBuriedAndSentBack() {
        let oldPhone = StatsStore(persisted: false)
        oldPhone.seed(days: [duplicatedDay(copies: 3)])
        let mac = StatsStore(persisted: false)

        XCTAssertTrue(mac.merge(remoteData: oldPhone.syncPayload()!),
                      "the tombstones have to go up so the phone drops its copies too")
        XCTAssertEqual(mac.allDays.first { !$0.sessionLog.isEmpty }?.sessionLog.count, 3)

        oldPhone.merge(remoteData: mac.syncPayload()!)
        XCTAssertEqual(oldPhone.allDays.first { !$0.sessionLog.isEmpty }?.sessionLog.count, 3)
    }

    func testTheSameSessionsAlwaysEncodeTheSame() {
        // Unsorted, a dictionary's order made every push look like a change.
        let stats = StatsStore(persisted: false)
        for minutes in [90, 60, 30] {
            stats.recordFocusSession(durationSeconds: 600, standingSeconds: 0, typeId: "focus",
                                     startDate: Date().addingTimeInterval(TimeInterval(-minutes * 60)))
        }
        let copy = StatsStore(persisted: false)
        copy.merge(remoteData: stats.syncPayload()!)
        XCTAssertEqual(stats.syncPayload(), copy.syncPayload())
    }

    func testSessionsTheServerLacksAreSentBack() {
        // 2026-10-13: the Mac's sessions never reached the server, and
        // merging the phone's copy — which lacked them — never sent them up.
        let phone = StatsStore(persisted: false)
        phone.recordBreakSession(durationSeconds: 300, typeId: "break",
                                 startDate: Date().addingTimeInterval(-600))

        let transport = FakeTransport()
        let (_, _, stats, sync) = makeDevice(transport)
        withExtendedLifetime(sync) {
            stats.recordFocusSession(durationSeconds: 1800, standingSeconds: 0, typeId: "focus",
                                     startDate: Date().addingTimeInterval(-3600))
            transport.deliver([SyncService.Key.sessions: phone.syncPayload()!])

            let published = expectation(description: "union uploaded")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { published.fulfill() }
            wait(for: [published], timeout: 4.0)

            phone.merge(remoteData: transport.storage[SyncService.Key.sessions]!)
            XCTAssertEqual(Set(phone.today.sessionLog.map(\.category)), ["focus", "break"])
        }
    }

    func testEditingSleepSchedulesAnUpload() {
        let transport = FakeTransport()
        let (_, sleep, _, sync) = makeDevice(transport)
        sleep.setEntry(SleepEntry(dateKey: DayRows.key(for: Date()),
                                  bedMinutes: -150, wakeMinutes: 420))
        sync.push()
        XCTAssertNotNil(transport.storage[SyncService.Key.sleep])
    }

    func testStoresAnnounceEditsToSync() {
        let transport = FakeTransport()
        let (habits, sleep, _, _) = makeDevice(transport)
        var announced = 0
        // attach() owns onChange; re-wrap to observe it fires at all.
        let habitHook = habits.onChange
        habits.onChange = { announced += 1; habitHook?() }
        let sleepHook = sleep.onChange
        sleep.onChange = { announced += 1; sleepHook?() }

        habits.add(name: "Read")
        sleep.setEntry(SleepEntry(dateKey: DayRows.key(for: Date()),
                                  bedMinutes: -120, wakeMinutes: 400))
        XCTAssertGreaterThanOrEqual(announced, 2, "edits must notify sync")
    }
}

/// Session types sync because session records reference them by id — a type
/// missing on one device would render its history as an unknown type.
@MainActor
final class SessionTypeSyncTests: XCTestCase {

    private let key = "cadence.sessionTypes.v2"

    func testRenamedTypeReachesTheOtherDevice() {
        let macStore = SessionTypeStore(persisted: false)
        var focus = macStore.config(for: "focus")!
        focus.name = "Deep Work"
        macStore.update(focus)

        let payload = macStore.syncPayload()!
        let phoneStore = SessionTypeStore(persisted: false)
        phoneStore.merge(remoteData: payload)

        XCTAssertEqual(phoneStore.config(for: "focus")?.name, "Deep Work")
    }

    func testCustomTypeAddedOnOneDeviceAppearsOnTheOther() {
        let macStore = SessionTypeStore(persisted: false)
        macStore.addType()
        let newID = macStore.types.first { $0.name == "New Type" }!.id

        let phoneStore = SessionTypeStore(persisted: false)
        phoneStore.merge(remoteData: macStore.syncPayload()!)

        XCTAssertNotNil(phoneStore.config(for: newID))
    }

    func testDeletedTypeStaysDeletedAfterMerge() {
        // The tombstone case: the phone still has the type, and its stock copy
        // must not resurrect it on the Mac.
        let macStore = SessionTypeStore(persisted: false)
        let phoneStore = SessionTypeStore(persisted: false)
        macStore.delete(id: "media")
        XCTAssertNil(macStore.config(for: "media"))

        macStore.merge(remoteData: phoneStore.syncPayload()!)
        XCTAssertNil(macStore.config(for: "media"), "a stale device must not resurrect a deleted type")
    }

    func testFreshInstallAdoptsAnotherDevicesCustomisations() {
        // Stock defaults are backdated, so a customised type wins over a fresh
        // install's untouched copy of the same id.
        let macStore = SessionTypeStore(persisted: false)
        var focus = macStore.config(for: "focus")!
        focus.name = "Deep Work"
        macStore.update(focus)
        let payload = macStore.syncPayload()!

        let freshPhone = SessionTypeStore(persisted: false)   // seeded with stock defaults
        freshPhone.merge(remoteData: payload)

        XCTAssertEqual(freshPhone.config(for: "focus")?.name, "Deep Work")
    }

    func testLegacyArrayFormatMigrates() {
        // v1 stored a bare array; those installs must keep their types. Uses
        // the real domain, so it saves and restores what was there.
        let saved = UserDefaults.standard.data(forKey: key)
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        var custom = SessionTypeConfig.defaultTypes
        custom[0].name = "My Focus"
        UserDefaults.standard.set(try! JSONEncoder().encode(custom), forKey: key)

        let store = SessionTypeStore()
        XCTAssertEqual(store.config(for: "focus")?.name, "My Focus")
        XCTAssertEqual(store.types.count, custom.count)
        XCTAssertNotNil(store.syncPayload(), "migrated store must be syncable")
    }
}

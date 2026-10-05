import XCTest
@testable import Cadence

/// The merge rules that make two-device sync safe. These are the invariants a
/// future CloudKit layer relies on, so they're tested directly.
final class MergeTests: XCTestCase {

    private func rec(_ value: Int, _ secondsAgo: TimeInterval) -> Mergeable<Int> {
        Mergeable(value, modified: Date().addingTimeInterval(-secondsAgo))
    }

    // MARK: - Last-write-wins

    func testNewerRemoteWins() {
        let merged = Merge.maps(local: ["a": rec(1, 100)], remote: ["a": rec(2, 10)])
        XCTAssertEqual(merged["a"]?.value, 2)
    }

    func testOlderRemoteLoses() {
        let merged = Merge.maps(local: ["a": rec(1, 10)], remote: ["a": rec(2, 100)])
        XCTAssertEqual(merged["a"]?.value, 1)
    }

    func testDisjointKeysUnion() {
        let merged = Merge.maps(local: ["a": rec(1, 10)], remote: ["b": rec(2, 10)])
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged["a"]?.value, 1)
        XCTAssertEqual(merged["b"]?.value, 2)
    }

    /// Merging must be order-independent, or two devices converge differently.
    func testMergeIsCommutative() {
        let a: MergeableMap<Int> = ["x": rec(1, 100), "y": rec(3, 5)]
        let b: MergeableMap<Int> = ["x": rec(2, 10), "z": rec(4, 50)]
        let ab = Merge.maps(local: a, remote: b)
        let ba = Merge.maps(local: b, remote: a)
        XCTAssertEqual(ab.mapValues(\.value), ba.mapValues(\.value))
    }

    /// Merging twice must change nothing the second time.
    func testMergeIsIdempotent() {
        let a: MergeableMap<Int> = ["x": rec(1, 100)]
        let b: MergeableMap<Int> = ["x": rec(2, 10), "y": rec(3, 20)]
        let once = Merge.maps(local: a, remote: b)
        let twice = Merge.maps(local: once, remote: b)
        XCTAssertEqual(once, twice)
    }

    // MARK: - Tombstones

    func testNewerTombstoneBeatsOlderValue() {
        let merged = Merge.maps(
            local: ["a": rec(1, 100)],
            remote: ["a": Mergeable<Int>.tombstone(modified: Date())]
        )
        XCTAssertNil(merged["a"]?.resolved, "a newer delete must not be undone by a stale value")
    }

    func testOlderTombstoneDoesNotEraseNewerValue() {
        let merged = Merge.maps(
            local: ["a": rec(5, 1)],
            remote: ["a": Mergeable<Int>.tombstone(modified: Date().addingTimeInterval(-500))]
        )
        XCTAssertEqual(merged["a"]?.resolved, 5, "a stale delete must not win over a newer edit")
    }

    func testCompactionDropsOldTombstonesOnly() {
        let map: MergeableMap<Int> = [
            "old": .tombstone(modified: Date().addingTimeInterval(-10_000)),
            "new": .tombstone(modified: Date()),
            "live": rec(1, 10_000),
        ]
        let compacted = Merge.compacted(map, olderThan: Date().addingTimeInterval(-5_000))
        XCTAssertNil(compacted["old"])
        XCTAssertNotNil(compacted["new"])
        XCTAssertNotNil(compacted["live"], "live values are never compacted, however old")
    }
}

/// Store-level behaviour that sync depends on.
final class StoreMergeTests: XCTestCase {

    func testClearedHabitTickIsRecordedNotAbsent() {
        // The bug tombstones prevent: unticking must be a *recorded* false, so
        // a device still holding `true` can't resurrect it.
        let store = HabitStore(persisted: false)
        let id = store.add(name: "Steps")
        let key = DayRows.key(for: Date())
        store.setCompleted(true, habitId: id, on: key)
        XCTAssertTrue(store.isCompleted(id, on: key))
        store.setCompleted(false, habitId: id, on: key)
        XCTAssertFalse(store.isCompleted(id, on: key))
    }

    func testDeletedHabitRemovesItsCompletions() {
        let store = HabitStore(persisted: false)
        let id = store.add(name: "Steps")
        let key = DayRows.key(for: Date())
        store.setCompleted(true, habitId: id, on: key)
        store.delete(id: id)
        XCTAssertTrue(store.habits.isEmpty)
        XCTAssertFalse(store.isCompleted(id, on: key))
    }

    func testDeleteEntryRemovesItAndReversesTotals() {
        let stats = StatsStore(persisted: false)
        let types = SessionTypeStore(persisted: false)
        let entry = stats.recordFocusSession(durationSeconds: 1800, standingSeconds: 0,
                                             typeId: "focus", startDate: Date())
        stats.deleteEntry(id: entry.id, sessionTypeStore: types)
        XCTAssertTrue(stats.today.sessionLog.isEmpty)
        XCTAssertEqual(stats.today.focusSessionsCompleted, 0)
        XCTAssertEqual(stats.today.totalFocusSeconds, 0)
    }

    func testDeletedSessionStaysDeletedThroughSync() {
        // The union merge would resurrect a plainly-removed entry from the
        // other device; the tombstone has to bury it in both directions.
        let phone = StatsStore(persisted: false)
        let mac = StatsStore(persisted: false)
        let types = SessionTypeStore(persisted: false)
        // A half-hour session that has just finished — sessions are logged
        // when they end, so their end is never in the future.
        let entry = phone.recordFocusSession(durationSeconds: 1800, standingSeconds: 0,
                                             typeId: "focus", startDate: Date().addingTimeInterval(-1800))
        mac.merge(remoteData: phone.syncPayload()!)
        XCTAssertEqual(mac.today.sessionLog.map(\.id), [entry.id])

        phone.deleteEntry(id: entry.id, sessionTypeStore: types)
        mac.merge(remoteData: phone.syncPayload()!)
        XCTAssertTrue(mac.today.sessionLog.isEmpty, "The tombstone should remove the mac's copy")

        // The phone hears back from a mac that adopted the tombstone — and
        // from its own pre-delete echo — and stays clean either way.
        phone.merge(remoteData: mac.syncPayload()!)
        XCTAssertTrue(phone.today.sessionLog.isEmpty)
    }

    func testHabitReorderPersistsThroughRecords() {
        let store = HabitStore(persisted: false)
        store.add(name: "A"); store.add(name: "B"); store.add(name: "C")
        let c = store.habits.first { $0.name == "C" }!.id
        let a = store.habits.first { $0.name == "A" }!.id
        store.move(id: c, to: a)
        XCTAssertEqual(store.habits.sorted { $0.sortOrder < $1.sortOrder }.map(\.name), ["C", "A", "B"])
    }

    // MARK: - Starter habits
    //
    // A fresh install seeds three starters before iCloud has answered, so a
    // device joining an account that already has habits used to end up with
    // both — 13 habits became 16, on that device and then everywhere.

    func testStarterHabitsUseFixedIds() {
        // Random ids meant two devices seeding the same three habits merged
        // into six, since records merge by id.
        let a = HabitStore(persisted: false)
        let b = HabitStore(persisted: false)
        a.seedStarterHabits()
        b.seedStarterHabits()
        b.merge(remoteData: a.syncPayload()!)
        XCTAssertEqual(b.habits.count, HabitStore.starterHabits.count)
    }

    func testStartersDropWhenRealHabitsSyncIn() {
        let existing = HabitStore(persisted: false)
        for name in ["Stretch", "Read", "Journal"] { existing.add(name: name) }

        let fresh = HabitStore(persisted: false)
        fresh.seedStarterHabits()
        fresh.merge(remoteData: existing.syncPayload()!)

        XCTAssertEqual(fresh.habits.map(\.name).sorted(), ["Journal", "Read", "Stretch"])
    }

    func testDroppedStartersDoNotComeBackOnTheOtherDevice() {
        // The placeholders must be tombstoned, not just dropped locally, or
        // the established device merges them straight back in.
        let existing = HabitStore(persisted: false)
        existing.add(name: "Stretch")

        let fresh = HabitStore(persisted: false)
        fresh.seedStarterHabits()
        fresh.merge(remoteData: existing.syncPayload()!)
        existing.merge(remoteData: fresh.syncPayload()!)

        XCTAssertEqual(existing.habits.map(\.name), ["Stretch"])
    }

    func testTickedStarterSurvivesMerge() {
        let existing = HabitStore(persisted: false)
        existing.add(name: "Stretch")

        let fresh = HabitStore(persisted: false)
        fresh.seedStarterHabits()
        let ticked = fresh.habits.first!.id
        fresh.setCompleted(true, habitId: ticked, on: DayRows.key(for: Date()))
        fresh.merge(remoteData: existing.syncPayload()!)

        XCTAssertTrue(fresh.habits.contains { $0.id == ticked })
        XCTAssertTrue(fresh.isCompleted(ticked, on: DayRows.key(for: Date())))
    }

    func testEditedStarterSurvivesMerge() {
        let existing = HabitStore(persisted: false)
        existing.add(name: "Stretch")

        let fresh = HabitStore(persisted: false)
        fresh.seedStarterHabits()
        var edited = fresh.habits.first!
        edited.name = "Sleep 9 hours"
        fresh.update(edited)
        fresh.merge(remoteData: existing.syncPayload()!)

        XCTAssertTrue(fresh.habits.contains { $0.name == "Sleep 9 hours" })
    }

    func testStartersSurviveMergeWithAnotherFreshInstall() {
        // Two brand-new devices: neither has real habits, so the starters
        // must stay — this is the case the placeholder rule must not eat.
        let a = HabitStore(persisted: false)
        let b = HabitStore(persisted: false)
        a.seedStarterHabits()
        b.seedStarterHabits()
        b.merge(remoteData: a.syncPayload()!)
        XCTAssertEqual(b.habits.count, HabitStore.starterHabits.count)
    }

    func testLegacyRandomIdStartersAreCleanedUp() {
        // What is actually on real devices: starters seeded by a build that
        // gave them random ids, so they match nothing we ship now and can only
        // be recognised by their backdated stamp.
        let legacy = """
        {"version":2,"completions":{},"habits":{
          "8E2C-1":{"m":0,"v":{"id":"8E2C-1","name":"Sleep 8 hours","icon":"face.smiling",
                               "colorName":"green","enabled":true,"sortOrder":0}},
          "8E2C-2":{"m":0,"v":{"id":"8E2C-2","name":"Movement","icon":"bolt.fill",
                               "colorName":"red","enabled":true,"sortOrder":1}}
        }}
        """.data(using: .utf8)!

        let established = HabitStore(persisted: false)
        established.add(name: "Stretch")

        // A device holding both: legacy starters plus the real list.
        let device = HabitStore(persisted: false)
        device.merge(remoteData: legacy)
        XCTAssertEqual(device.habits.count, 2)
        device.merge(remoteData: established.syncPayload()!)
        XCTAssertEqual(device.habits.map(\.name), ["Stretch"])

        // And the cleanup travels: tombstones, so the established device
        // doesn't hold on to the copies it already synced.
        established.merge(remoteData: legacy)
        XCTAssertEqual(established.habits.count, 3)
        established.merge(remoteData: device.syncPayload()!)
        XCTAssertEqual(established.habits.map(\.name), ["Stretch"])
    }

    func testSleepDeleteLeavesNoEntry() {
        let store = SleepStore(persisted: false)
        let key = DayRows.key(for: Date())
        store.setEntry(SleepEntry(dateKey: key, bedMinutes: -150, wakeMinutes: 420))
        XCTAssertNotNil(store.entry(for: key))
        store.setEntry(SleepEntry(dateKey: key, bedMinutes: nil, wakeMinutes: nil))
        XCTAssertNil(store.entry(for: key))
    }

    /// Two devices logging different sessions on the same day must end up with
    /// both, not one file overwriting the other.
    func testSessionsUnionAcrossDevices() {
        let calendar = Calendar.current
        let start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
        let dateKey = DayRows.key(for: start)

        func entry(_ hour: Int) -> SessionEntry {
            let s = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: Date())!
            return SessionEntry(id: UUID(), category: "focus", durationSeconds: 1800,
                                startDate: s, endDate: s.addingTimeInterval(1800))
        }

        let deviceA = StatsStore(persisted: false)
        var dayA = DailyStats(date: dateKey)
        dayA.sessionLog = [entry(9)]
        deviceA.seed(days: [dayA])

        let deviceB = StatsStore(persisted: false)
        var dayB = DailyStats(date: dateKey)
        dayB.sessionLog = [entry(14)]
        deviceB.seed(days: [dayB])

        let remote = try! JSONEncoder().encode(deviceB.sessionRecords())
        deviceA.merge(remoteData: remote)

        let logged = deviceA.allDays.first { $0.date == dateKey }?.sessionLog ?? []
        XCTAssertEqual(logged.count, 2, "both devices' sessions must survive the merge")
    }

    func testMergingSameSessionsTwiceDoesNotDuplicate() {
        let calendar = Calendar.current
        let start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
        let dateKey = DayRows.key(for: start)
        let shared = SessionEntry(id: UUID(), category: "focus", durationSeconds: 1800,
                                  startDate: start, endDate: start.addingTimeInterval(1800))
        let store = StatsStore(persisted: false)
        var day = DailyStats(date: dateKey)
        day.sessionLog = [shared]
        store.seed(days: [day])

        let remote = try! JSONEncoder().encode(store.sessionRecords())
        store.merge(remoteData: remote)
        store.merge(remoteData: remote)

        XCTAssertEqual(store.allDays.first { $0.date == dateKey }?.sessionLog.count, 1)
    }
}

/// The wire format is the thing most likely to silently destroy data, so it's
/// pinned here: compact output, and old files still decoding correctly.
final class MergeableEncodingTests: XCTestCase {

    func testCompactRoundTrip() throws {
        let record = Mergeable("hello", modified: Date(timeIntervalSince1970: 1_700_000_000))
        let data = try JSONEncoder().encode(record)
        let json = String(data: data, encoding: .utf8)!
        XCTAssertTrue(json.contains("\"v\""), "value should use the short key")
        XCTAssertTrue(json.contains("\"m\""), "modified should use the short key")
        XCTAssertFalse(json.contains("isDeleted"), "a live record shouldn't store the flag")

        let decoded = try JSONDecoder().decode(Mergeable<String>.self, from: data)
        XCTAssertEqual(decoded, record)
    }

    func testTombstoneOmitsItsValue() throws {
        let data = try JSONEncoder().encode(Mergeable<String>.tombstone())
        let json = String(data: data, encoding: .utf8)!
        XCTAssertFalse(json.contains("\"v\""), "a tombstone's value is meaningless")
        XCTAssertTrue(json.contains("\"d\":true"))
        XCTAssertTrue(try JSONDecoder().decode(Mergeable<String>.self, from: data).isDeleted)
    }

    /// Files written before the compact encoding must still load — and with
    /// the right date, since the old format counted from 2001, not 1970.
    func testLegacyFormatStillDecodes() throws {
        let legacy = #"{"value":true,"modified":809301153.324407,"isDeleted":false}"#
        let decoded = try JSONDecoder().decode(Mergeable<Bool>.self, from: Data(legacy.utf8))
        XCTAssertEqual(decoded.value, true)
        XCTAssertFalse(decoded.isDeleted)
        XCTAssertEqual(decoded.modified,
                       Date(timeIntervalSinceReferenceDate: 809301153.324407))
        // Sanity: that's 2026, not 1995.
        XCTAssertGreaterThan(Calendar.current.component(.year, from: decoded.modified), 2020)
    }

    func testLegacyTombstoneStillDecodes() throws {
        let legacy = #"{"value":null,"modified":809301153.0,"isDeleted":true}"#
        let decoded = try JSONDecoder().decode(Mergeable<Bool>.self, from: Data(legacy.utf8))
        XCTAssertTrue(decoded.isDeleted)
        XCTAssertNil(decoded.resolved)
    }

    /// The regression that rounding the timestamp introduced: two edits in the
    /// same second must still order correctly.
    func testSubSecondEditsStillOrder() throws {
        let earlier = Mergeable("a", modified: Date(timeIntervalSince1970: 1_700_000_000.100))
        let later = Mergeable("b", modified: Date(timeIntervalSince1970: 1_700_000_000.400))
        let merged = Merge.maps(local: ["k": earlier], remote: ["k": later])
        XCTAssertEqual(merged["k"]?.resolved, "b", "the newer edit must win within the same second")
    }
}

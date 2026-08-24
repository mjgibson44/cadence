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

    func testHabitReorderPersistsThroughRecords() {
        let store = HabitStore(persisted: false)
        store.add(name: "A"); store.add(name: "B"); store.add(name: "C")
        let c = store.habits.first { $0.name == "C" }!.id
        let a = store.habits.first { $0.name == "A" }!.id
        store.move(id: c, to: a)
        XCTAssertEqual(store.habits.sorted { $0.sortOrder < $1.sortOrder }.map(\.name), ["C", "A", "B"])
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

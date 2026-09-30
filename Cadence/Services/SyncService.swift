import Foundation
import Observation

/// Where synced blobs live. Abstracted so the orchestration below can be
/// tested without iCloud (and so CloudKit could replace the transport later
/// without touching the merge logic).
protocol SyncTransport: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ data: Data, forKey key: String)
    /// Nudges the backing store to exchange with the server.
    func synchronize()
    /// Removes every synced record from the server. Used by Reset.
    func deleteAll()
    /// Asks the transport to go and read the server *now*. KVS keeps its cache
    /// live for free; CloudKit has to fetch, and without this it would only
    /// ever upload — `data(forKey:)` reads a cache nothing refills.
    func refresh()
    /// Called when another device's changes arrive.
    var onExternalChange: (([String]) -> Void)? { get set }
    /// Every key this app syncs. CloudKit fetches these by record id rather
    /// than querying, which needs no schema index; other transports ignore it.
    var trackedKeys: [String] { get set }
}

/// iCloud key-value storage. Chosen over CloudKit records because Cadence's
/// data is small (tens of KB), already shaped as mergeable maps, and KVS
/// pushes changes between devices within seconds for free.
///
/// Watch the ceiling: KVS allows 1MB total. Habits and sleep are trivially
/// small, but the session log grows daily — see `SyncService.isNearCapacity`.
final class CloudKeyValueTransport: SyncTransport {
    var trackedKeys: [String] = []

    /// `NSUbiquitousKeyValueStore.default` throws an Objective-C exception —
    /// not catchable in Swift — when the app lacks the KVS entitlement or the
    /// user isn't signed into iCloud. So check first and fall back to a no-op
    /// transport rather than crashing an unsigned build.
    static var isAvailable: Bool {
        FileManager.default.ubiquityIdentityToken != nil
    }

    var onExternalChange: (([String]) -> Void)?
    private let store = NSUbiquitousKeyValueStore.default
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: store,
            queue: .main
        ) { [weak self] note in
            let changed = note.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String] ?? []
            self?.onExternalChange?(changed)
        }
        store.synchronize()
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func data(forKey key: String) -> Data? { store.data(forKey: key) }
    func set(_ data: Data, forKey key: String) { store.set(data, forKey: key) }
    func synchronize() { store.synchronize() }
    func refresh() { store.synchronize() }
    func deleteAll() {
        for key in trackedKeys { store.removeObject(forKey: key) }
        store.synchronize()
    }
}

/// Keeps the three history stores in step across devices.
///
/// The flow is deliberately simple because the stores do the hard part: every
/// record is timestamped, so "merge whatever the other device has, then
/// re-upload the union" converges no matter who wrote last or in what order.
@Observable
final class SyncService {
    enum Key {
        static let habits = "cadence.sync.habits"
        static let sleep = "cadence.sync.sleep"
        static let sessions = "cadence.sync.sessions"
        /// Session type definitions — synced because session records reference
        /// them by id, so a type missing on one device renders as unknown.
        static let sessionTypes = "cadence.sync.sessionTypes"
        /// The single in-flight session (or a tombstone when idle).
        static let liveSession = "cadence.sync.liveSession"
        /// The sit/stand clock that goes with it.
        static let posture = "cadence.sync.posture"
        /// What each day was: home or office, usual or not.
        static let dayContexts = "cadence.sync.dayContexts"
        /// The ideal day, one per day type.
        static let dayTemplates = "cadence.sync.dayTemplates"

        /// Every key, in the order they're merged: the live session before
        /// the posture clock that belongs to it.
        static let all = [habits, sleep, sessions, sessionTypes, dayContexts, dayTemplates,
                          liveSession, posture]
    }

    /// KVS caps at 1MB across all keys; warn well before that.
    private static let capacityWarningBytes = 700_000

    private(set) var lastSyncedAt: Date?
    private(set) var isNearCapacity = false
    /// Human-readable backend name and the transport's last report, shown in
    /// Settings so failures are visible instead of silent.
    private(set) var backendName = "Local only"
    private(set) var lastStatus: String?
    /// Sticky: cleared only by a successful fetch, so a later upload success
    /// can't disguise a read that's still broken.
    private(set) var lastError: String?

    /// Called when another device starts, changes, or ends the live session.
    /// `nil` means "no session running there now".
    var onRemoteLiveSession: ((Session?) -> Void)?
    /// The live-session record this device last wrote or accepted, so an
    /// incoming copy can be compared without re-reading the transport.
    private var liveSessionRecord: Mergeable<Session>?
    /// Called when the sit/stand clock changes on another device.
    var onRemotePosture: ((PostureState) -> Void)?
    private var postureRecord: Mergeable<PostureState>?

    /// Mutable because a CloudKit transport that can't reach the server is
    /// swapped for key-value storage mid-launch — see `noteCloudKitFailure`.
    private var transport: SyncTransport
    private weak var habitStore: HabitStore?
    private weak var sleepStore: SleepStore?
    private weak var statsStore: StatsStore?
    private weak var sessionTypeStore: SessionTypeStore?
    private weak var dayContextStore: DayContextStore?
    private weak var dayTemplateStore: DayTemplateStore?
    /// Guards against the upload we just made bouncing back as a "change".
    private var isApplyingRemote = false
    /// Coalesces bursts of edits (dragging across sleep cells, ticking several
    /// habits) into one upload.
    private var pendingPush: Timer?
    private var cloudKitFailures = 0
    /// Set by a reset: this process must not read or write again, or an
    /// in-flight fetch will restore what was just erased.
    private var isDisabled = false

    init(transport: SyncTransport) {
        self.transport = transport
        backendName = Self.name(for: transport)
        #if canImport(CloudKit)
        (transport as? CloudKitTransport)?.onStatus = { [weak self] message, isError in
            guard let self else { return }
            self.lastStatus = message
            if isError {
                self.lastError = message
                self.noteCloudKitFailure()
            } else if message.hasPrefix("fetched") || message.hasPrefix("no data") {
                self.lastError = nil          // reading works again
                self.cloudKitFailures = 0
            }
        }
        #endif
    }

    func attach(
        habitStore: HabitStore,
        sleepStore: SleepStore,
        statsStore: StatsStore,
        sessionTypeStore: SessionTypeStore? = nil,
        dayContextStore: DayContextStore? = nil,
        dayTemplateStore: DayTemplateStore? = nil
    ) {
        self.habitStore = habitStore
        self.sleepStore = sleepStore
        self.statsStore = statsStore
        self.sessionTypeStore = sessionTypeStore
        self.dayContextStore = dayContextStore
        self.dayTemplateStore = dayTemplateStore
        transport.trackedKeys = Key.all
        transport.onExternalChange = { [weak self] keys in
            self?.pullRemoteChanges(keys: keys)
        }
        // Only now is the transport able to fetch anything.
        transport.refresh()
        // Any local edit publishes itself; without this, changes only ever
        // reached the other device on next launch.
        let announce: () -> Void = { [weak self] in self?.schedulePush() }
        habitStore.onChange = announce
        sleepStore.onChange = announce
        statsStore.onChange = announce
        sessionTypeStore?.onChange = announce
        dayContextStore?.onChange = announce
        dayTemplateStore?.onChange = announce
    }

    /// Sync that can't read is worse than no sync — it looks fine on whichever
    /// device you touched last while silently ignoring the other. After a few
    /// consecutive CloudKit failures, fall back to key-value storage, which is
    /// proven and (post-cleanup) has ample headroom.
    ///
    /// The fallback swaps the transport *now* and persists nothing, for two
    /// reasons learned the hard way. Persisting it stranded a device on
    /// key-value forever — including after the CloudKit problem was fixed
    /// server-side (an undeployed production schema, say). And a per-device
    /// permanent fallback splits the fleet: the Mac keeps writing CloudKit
    /// records the phone no longer reads, so the two stop syncing entirely
    /// while both report success. Swapping in-launch means every launch
    /// retries CloudKit and heals itself the moment the server cooperates,
    /// and a device that can't use CloudKit still meets the others in KVS.
    private func noteCloudKitFailure() {
        #if canImport(CloudKit)
        cloudKitFailures += 1
        guard cloudKitFailures >= 3, transport is CloudKitTransport,
              CloudKeyValueTransport.isAvailable, !isDisabled else { return }
        fallBack(to: CloudKeyValueTransport())
        lastError = (lastError ?? "") + " — fell back to key-value sync"
        #endif
    }

    /// Swaps the live transport, re-wiring everything `attach` set up on the
    /// old one, then syncs so the replacement is caught up within this launch.
    /// Internal rather than private so tests can exercise the re-wiring
    /// without a real CloudKit container.
    func fallBack(to newTransport: SyncTransport) {
        // Silence the old transport: an in-flight CloudKit task completing
        // late would otherwise overwrite status or double-apply a change.
        transport.onExternalChange = nil
        #if canImport(CloudKit)
        (transport as? CloudKitTransport)?.onStatus = nil
        #endif
        newTransport.trackedKeys = transport.trackedKeys
        newTransport.onExternalChange = { [weak self] keys in
            self?.pullRemoteChanges(keys: keys)
        }
        transport = newTransport
        backendName = Self.name(for: newTransport)
        // The sticky lastError keeps telling the story; the transient status
        // line shouldn't keep describing a transport no longer in use.
        lastStatus = nil
        sync()
    }

    private static func name(for transport: SyncTransport) -> String {
        switch transport {
        case is NoSyncTransport: return "Local only"
        case is CloudKeyValueTransport: return "iCloud (key-value)"
        default: return "iCloud (CloudKit)"
        }
    }

    /// Clears this device's synced records from the server, so a local reset
    /// isn't undone by the next fetch — or by the other device re-uploading.
    func deleteRemoteData() {
        pendingPush?.invalidate()
        transport.deleteAll()
        // Stays off for the rest of the process; the app is meant to be
        // relaunched into its defaults after a reset.
        isDisabled = true
        lastStatus = "erased"
    }

    /// Uploads shortly after an edit, collapsing rapid successive edits into a
    /// single push.
    func schedulePush(after delay: TimeInterval = 1.5) {
        guard !isApplyingRemote else { return }
        pendingPush?.invalidate()
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            self?.push()
        }
        RunLoop.main.add(timer, forMode: .common)
        pendingPush = timer
    }

    /// Merge anything waiting, then publish our union. Safe to call often —
    /// merges are idempotent.
    func sync() {
        guard !isDisabled else { return }
        // Ask the server for anything new; the merge runs from the transport's
        // completion callback, since a fetch can't be synchronous.
        transport.refresh()
        pullRemoteChanges(keys: Key.all)
        push()
    }

    // MARK: - Live session

    /// Publishes the running session (or a tombstone when it ends). Stored as
    /// absolute dates, so each device computes its own remaining time and no
    /// countdown drift accumulates between them.
    func pushLiveSession(_ session: Session?) {
        guard !isApplyingRemote else { return }
        let record = session.map { Mergeable($0) } ?? Mergeable<Session>.tombstone()
        liveSessionRecord = record
        guard let data = try? JSONEncoder().encode(record) else { return }
        transport.set(data, forKey: Key.liveSession)
        transport.synchronize()
    }

    /// Adopts the other device's session when its record is strictly newer.
    /// Ties and older records are ignored, so this can't fight with a local
    /// change made at the same moment.
    private func pullLiveSession() {
        guard let data = transport.data(forKey: Key.liveSession),
              let remote = try? JSONDecoder().decode(Mergeable<Session>.self, from: data)
        else { return }
        if let mine = liveSessionRecord, remote.modified <= mine.modified { return }
        liveSessionRecord = remote
        onRemoteLiveSession?(remote.resolved)
    }

    // MARK: - Posture

    /// Publishes the sit/stand clock. Stored as an anchor instant plus banked
    /// totals — never a countdown — so a device reading this record later
    /// arrives at the same remaining time instead of restarting the phase.
    func pushPosture(_ state: PostureState) {
        guard !isApplyingRemote, !isDisabled else { return }
        let record = Mergeable(state)
        postureRecord = record
        guard let data = try? JSONEncoder().encode(record) else { return }
        transport.set(data, forKey: Key.posture)
        transport.synchronize()
    }

    /// Adopts the other device's clock when its record is strictly newer, on
    /// the same terms as the live session it belongs to.
    private func pullPosture() {
        guard let data = transport.data(forKey: Key.posture),
              let remote = try? JSONDecoder().decode(Mergeable<PostureState>.self, from: data),
              let state = remote.resolved
        else { return }
        if let mine = postureRecord, remote.modified <= mine.modified { return }
        postureRecord = remote
        onRemotePosture?(state)
    }

    /// Uploads this device's records. Called after local edits and on sync.
    func push() {
        guard !isApplyingRemote, !isDisabled else { return }
        var total = 0
        if let data = habitStore?.syncPayload() {
            transport.set(data, forKey: Key.habits)
            total += data.count
        }
        if let data = sleepStore?.syncPayload() {
            transport.set(data, forKey: Key.sleep)
            total += data.count
        }
        if let data = statsStore?.syncPayload() {
            transport.set(data, forKey: Key.sessions)
            total += data.count
        }
        if let data = sessionTypeStore?.syncPayload() {
            transport.set(data, forKey: Key.sessionTypes)
            total += data.count
        }
        if let data = dayContextStore?.syncPayload() {
            transport.set(data, forKey: Key.dayContexts)
            total += data.count
        }
        if let data = dayTemplateStore?.syncPayload() {
            transport.set(data, forKey: Key.dayTemplates)
            total += data.count
        }
        transport.synchronize()
        isNearCapacity = total > Self.capacityWarningBytes
        lastSyncedAt = Date()
    }

    /// Folds in the other device's records for the given keys.
    private func pullRemoteChanges(keys: [String]) {
        guard !isDisabled else { return }
        isApplyingRemote = true
        // Set when merging didn't just absorb the other device's data but
        // produced records of our own — the habit store tombstones untouched
        // starters on merge, and those deletions have to reach the other
        // devices. `isApplyingRemote` suppresses the store's own push callback
        // (rightly, or every merge would echo), so the push is re-issued below
        // once the flag is clear.
        var producedLocalChanges = false

        if keys.contains(Key.habits), let data = transport.data(forKey: Key.habits) {
            producedLocalChanges = habitStore?.merge(remoteData: data) ?? false
        }
        if keys.contains(Key.sleep), let data = transport.data(forKey: Key.sleep) {
            sleepStore?.merge(remoteData: data)
        }
        if keys.contains(Key.sessions), let data = transport.data(forKey: Key.sessions) {
            statsStore?.merge(remoteData: data)
        }
        if keys.contains(Key.sessionTypes), let data = transport.data(forKey: Key.sessionTypes) {
            sessionTypeStore?.merge(remoteData: data)
        }
        if keys.contains(Key.dayContexts), let data = transport.data(forKey: Key.dayContexts) {
            dayContextStore?.merge(remoteData: data)
        }
        if keys.contains(Key.dayTemplates), let data = transport.data(forKey: Key.dayTemplates) {
            dayTemplateStore?.merge(remoteData: data)
        }
        if keys.contains(Key.liveSession) {
            pullLiveSession()
        }
        // After the session: adopting a session starts the clock, and this
        // then hands it the phase it's really at on the other device.
        if keys.contains(Key.posture) {
            pullPosture()
        }
        lastSyncedAt = Date()
        isApplyingRemote = false
        // Terminates rather than ping-pongs: the answering device's own merge
        // absorbs this and changes nothing, so it doesn't push back.
        if producedLocalChanges { schedulePush() }
    }
}

/// Used when iCloud isn't available: the app stays fully functional, just
/// local-only.
final class NoSyncTransport: SyncTransport {
    var onExternalChange: (([String]) -> Void)?
    var trackedKeys: [String] = []
    func data(forKey key: String) -> Data? { nil }
    func set(_ data: Data, forKey key: String) {}
    func synchronize() {}
    func refresh() {}
    func deleteAll() {}
}

extension SyncService {
    /// True while running under XCTest. The test host shares the app's bundle
    /// and iCloud identity, so a test that reaches the real transport uploads
    /// its fixtures to the user's account — which is exactly how ~70 fake
    /// habits once appeared on real devices. Never sync from tests.
    static var isRunningTests: Bool {
        NSClassFromString("XCTestCase") != nil
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    /// Cloud-backed when iCloud is usable, inert otherwise (and always inert
    /// under tests). CloudKit first — the session log grows without bound and
    /// would eventually hit the KVS 1MB ceiling — with an automatic in-launch
    /// fall-back to key-value storage when CloudKit misbehaves
    /// (`noteCloudKitFailure`).
    static func makeDefault() -> SyncService {
        guard CloudKeyValueTransport.isAvailable, !isRunningTests else {
            return SyncService(transport: NoSyncTransport())
        }
        // An earlier build *persisted* the key-value fallback here, which
        // stranded any device that ever saw three CloudKit failures on KVS
        // for good. The preference is gone; clear stale copies so those
        // devices retry CloudKit.
        UserDefaults.standard.removeObject(forKey: "cadence.sync.backend")
        #if canImport(CloudKit)
        return SyncService(transport: CloudKitTransport())
        #else
        return SyncService(transport: CloudKeyValueTransport())
        #endif
    }

    var isCloudEnabled: Bool { CloudKeyValueTransport.isAvailable }
}

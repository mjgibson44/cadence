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

/// Keeps what's been recorded in step across devices: the session log, habits,
/// sleep, session types, and the day's plan and ideal day. Not the session
/// that's running — each device runs its own, and what it logs is what syncs.
/// The Mac does publish what it's running and planning, as the live day, but
/// only for the phone to show; nothing adopts it.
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
        /// What each day was: home or office, usual or not.
        static let dayContexts = "cadence.sync.dayContexts"
        /// The ideal day, one per day type.
        static let dayTemplates = "cadence.sync.dayTemplates"

        /// Every key. The running session and its sit/stand clock aren't
        /// among them: each device runs its own, and only what it logs syncs.
        static let all = [habits, sleep, sessions, sessionTypes, dayContexts, dayTemplates]

        /// Today's plan and the session running it — a `LiveDay`, published
        /// by whichever device holds the day and shown by the others. Not
        /// among `all`: it isn't a store, and it's replaced rather than merged.
        static let live = "cadence.sync.live"

        /// Everything the transport syncs.
        static let tracked = all + [live]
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

    /// Hands over the live day when another device's arrives.
    var onLiveDay: ((Data) -> Void)?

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
    /// An explicit `push()` that arrived while applying — sent afterwards.
    private var pushWantedDuringApply = false
    /// Coalesces bursts of edits (dragging across sleep cells, ticking several
    /// habits) into one upload.
    private var pendingPush: Timer?
    private var cloudKitFailures = 0
    /// Set by a reset: this process must not read or write again, or an
    /// in-flight fetch will restore what was just erased.
    private var isDisabled = false
    /// The live day as last published, and the upload waiting to carry it.
    private var liveData: Data?
    private var pendingLive: Timer?
    /// The backstop for a push that never comes: a fetch every so often while
    /// the app is running.
    private var pollTimer: Timer?

    init(transport: SyncTransport) {
        self.transport = transport
        backendName = Self.name(for: transport)
        wireCloudKit(transport)
    }

    /// What only the CloudKit transport needs: its status line, and a way to
    /// read the stores at the moment it builds a record.
    private func wireCloudKit(_ transport: SyncTransport) {
        #if canImport(CloudKit)
        guard let cloud = transport as? CloudKitTransport else { return }
        cloud.onStatus = { [weak self] message, isError in
            guard let self else { return }
            self.lastStatus = message
            if isError {
                self.lastError = message
                self.noteCloudKitFailure()
            } else if message.hasPrefix("fetched") || message.hasPrefix("up to date") {
                self.lastError = nil          // reading works again
                self.cloudKitFailures = 0
                self.lastSyncedAt = Date()
            }
        }
        cloud.payloadProvider = { [weak self] key in self?.payload(for: key) }
        #endif
    }

    /// What this device holds for a key, as it stands right now.
    func payload(for key: String) -> Data? {
        guard !isDisabled else { return nil }
        switch key {
        case Key.habits: return habitStore?.syncPayload()
        case Key.sleep: return sleepStore?.syncPayload()
        case Key.sessions: return statsStore?.syncPayload()
        case Key.sessionTypes: return sessionTypeStore?.syncPayload()
        case Key.dayContexts: return dayContextStore?.syncPayload()
        case Key.dayTemplates: return dayTemplateStore?.syncPayload()
        case Key.live: return liveData
        default: return nil
        }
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
        transport.trackedKeys = Key.tracked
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
    /// Only failures the sync engine won't retry count: an undeployed
    /// production schema, a full iCloud, a missing entitlement. Being offline
    /// used to count too, so a Mac waking from sleep before its Wi-Fi came
    /// back fell to key-value storage — and stayed there for days, since a
    /// Mac app is rarely relaunched, while the phone read CloudKit. Both
    /// reported success; neither saw the other. The engine waits those out.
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
        if let cloud = transport as? CloudKitTransport {
            cloud.onStatus = nil
            cloud.payloadProvider = nil
            cloud.stop()
        }
        #endif
        newTransport.trackedKeys = transport.trackedKeys
        newTransport.onExternalChange = { [weak self] keys in
            self?.pullRemoteChanges(keys: keys)
        }
        transport = newTransport
        wireCloudKit(newTransport)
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
        pendingLive?.invalidate()
        pollTimer?.invalidate()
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
        pullRemoteChanges(keys: Key.tracked)
        push()
    }

    /// Reads without publishing — for polling, and for a push saying another
    /// device changed something. Merging what arrives never needs an upload
    /// in reply, so nothing here can set two devices answering each other.
    func fetchRemoteChanges() {
        guard !isDisabled else { return }
        transport.refresh()
    }

    /// The same, finishing only once the fetch has: a push that wakes the
    /// app in the background has to say when it's done.
    func fetchRemoteChangesNow() async {
        guard !isDisabled else { return }
        #if canImport(CloudKit)
        if let cloud = transport as? CloudKitTransport {
            await cloud.fetchNow()
            return
        }
        #endif
        transport.refresh()
    }

    /// Fetches every `interval` while the process runs. Pushes do the real
    /// work; this catches whatever one misses. On the phone the timer only
    /// fires while the app is in front, which is when it matters.
    ///
    /// `quickly`, while it says so, fetches every `quickInterval` instead —
    /// for a device running the day, which has to hear within moments when
    /// another takes it over. A push should say so first; on 2026-10-13 one
    /// from the phone never reached the Mac, which ran on beside it until
    /// its five-minute poll.
    func startPolling(every interval: TimeInterval, quickInterval: TimeInterval = 30,
                      quickly: (() -> Bool)? = nil) {
        pollTimer?.invalidate()
        var lastFetch = Date()
        let tick = quickly == nil ? interval : min(interval, quickInterval)
        let timer = Timer(timeInterval: tick, repeats: true) { [weak self] _ in
            let now = Date()
            guard now.timeIntervalSince(lastFetch) >= interval - 1 || quickly?() == true else { return }
            lastFetch = now
            self?.fetchRemoteChanges()
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    /// Takes another device's live day as what this one would send — so a
    /// device that has let go of the day never puts its own copy back over
    /// the one that took it, not even as a retry after a conflict.
    func adoptLive(_ data: Data) {
        pendingLive?.invalidate()
        pendingLive = nil
        liveData = data
    }

    /// Sends this device's live day again as it stands — after an older
    /// record from another device landed on top of it.
    func republishLive() {
        guard !isDisabled, let data = liveData else { return }
        transport.set(data, forKey: Key.live)
        transport.synchronize()
    }

    /// Publishes the day held here for the other devices. Only a change is
    /// sent, a beat after it settles — a session ending replans the day, and
    /// the two should go as one.
    func publishLive(_ live: LiveDay) {
        guard !isDisabled, let data = try? LiveDay.encoder.encode(live), data != liveData else { return }
        liveData = data
        pendingLive?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: false) { [weak self] _ in
            guard let self, !self.isDisabled, let data = self.liveData else { return }
            self.transport.set(data, forKey: Key.live)
            self.transport.synchronize()
        }
        RunLoop.main.add(timer, forMode: .common)
        pendingLive = timer
    }

    /// Uploads this device's records. Called after local edits and on sync.
    func push() {
        guard !isDisabled else { return }
        // Asked for by the app while another device's change is being
        // applied — a device letting go of the day logs what it ran — so it
        // goes once that's done. Dropped, the session stayed on this device
        // until something else here changed.
        guard !isApplyingRemote else {
            pushWantedDuringApply = true
            return
        }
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
        if keys.contains(Key.sessions), let data = transport.data(forKey: Key.sessions),
           statsStore?.merge(remoteData: data) == true {
            producedLocalChanges = true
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
        if keys.contains(Key.live), let data = transport.data(forKey: Key.live) {
            onLiveDay?(data)
        }
        lastSyncedAt = Date()
        isApplyingRemote = false
        // Terminates rather than ping-pongs: the answering device's own merge
        // absorbs this and changes nothing, so it doesn't push back.
        if producedLocalChanges || pushWantedDuringApply { schedulePush() }
        pushWantedDuringApply = false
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
    ///
    /// The screenshot demo counts as one too: it runs on made-up data and
    /// must leave the real account, settings and files alone just the same.
    static var isRunningTests: Bool {
        #if DEBUG
        if ScreenshotDemo.isActive { return true }
        #endif
        return NSClassFromString("XCTestCase") != nil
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

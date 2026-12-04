#if canImport(CloudKit)
import CloudKit
import CryptoKit
import Foundation

/// CloudKit-backed sync, driven by `CKSyncEngine`.
///
/// Deliberately the *same shape* as the key-value transport: one record per
/// sync key, holding an opaque blob. All the merge logic stays in the stores,
/// so swapping transports can't change what "newer wins" means.
///
/// The engine is what makes this push-driven. Its records live in a custom
/// zone, which — unlike the default zone this used to use — can carry a
/// database subscription, so a change on one device sends a silent push to
/// the others and they fetch it within seconds rather than on next launch.
/// The engine also creates that zone before writing to it (the trap that
/// drove the first version into the default zone: reading a custom zone that
/// didn't exist yet failed with `serverRejectedRequest`), fetches only what
/// changed since last time, and retries offline, throttled and signed-out
/// failures itself, so those no longer count against the transport.
///
/// The blob rides as a `CKAsset` (a file) rather than a `Data` field, because
/// CloudKit caps a record's non-asset fields at ~1MB — the very ceiling this
/// transport exists to escape. Assets have no practical limit.
final class CloudKitTransport: SyncTransport, CKSyncEngineDelegate, @unchecked Sendable {
    static let containerID = "iCloud.com.mjgibson44.cadence"
    /// The same record type the default-zone transport wrote, so moving zones
    /// needs no schema change — Production has no just-in-time schema, and a
    /// new type would need deploying by hand before TestFlight could sync.
    private static let recordType = "SyncBlob"
    static let zoneID = CKRecordZone.ID(zoneName: "CadenceSync")

    var onExternalChange: (([String]) -> Void)?
    var trackedKeys: [String] = []
    /// Surfaced in Settings so a silent CloudKit failure is visible rather
    /// than looking like "sync just doesn't work". `isError` is only set for
    /// failures the engine won't retry by itself — being offline is waiting,
    /// not failing.
    var onStatus: ((_ message: String, _ isError: Bool) -> Void)?
    /// What to upload for a key, asked at the moment a record is built rather
    /// than when the edit happened. A save that lost a race to another device
    /// is merged and sent again, and it's the merged union that has to go —
    /// not the copy that was current when the first attempt was queued.
    /// Called on the main actor. Falls back to the last `set` for the key.
    var payloadProvider: ((String) -> Data?)?

    private let container: CKContainer
    private var database: CKDatabase { container.privateCloudDatabase }
    private let defaults: UserDefaults

    /// Guards every mutable field below. The engine calls in on its own
    /// queue while the app calls `set` and `data(forKey:)` from the main
    /// thread. Never held across an `await`.
    private let lock = NSLock()
    private var engine: CKSyncEngine?
    /// Set by `deleteAll` and `stop`: nothing more is read, written or saved.
    private var isStopped = false
    /// The last blob each key had on the server, as fetched — what
    /// `data(forKey:)` answers with.
    private var cache: [String: Data] = [:]
    /// What `set` was last handed per key, for when there's no provider.
    private var outgoing: [String: Data] = [:]
    /// Each record's server-side metadata, archived. Saving with it says
    /// "this replaces the version I last saw"; without it a save collides
    /// with whatever is there. Persisted.
    private var systemFields: [String: Data] = [:]
    /// A digest of what the server holds per key, so an edit that changes
    /// nothing isn't uploaded. Persisted.
    private var serverDigests: [String: String] = [:]
    /// What's being uploaded per key, until the engine reports back.
    private var inFlight: [String: (url: URL, digest: String)] = [:]
    private var hasReadLegacyZone = false
    /// A send under way, and whether another was asked for meanwhile.
    private var isSending = false
    private var sendsAgain = false
    /// The same for fetches.
    private var isFetching = false
    private var fetchesAgain = false

    private enum DefaultsKey {
        static let engineState = "cadence.cloudSync.engineState"
        static let systemFields = "cadence.cloudSync.systemFields"
        static let serverDigests = "cadence.cloudSync.serverDigests"
    }

    init(container: CKContainer = CKContainer(identifier: CloudKitTransport.containerID),
         defaults: UserDefaults = .standard) {
        self.container = container
        self.defaults = defaults
        systemFields = defaults.dictionary(forKey: DefaultsKey.systemFields) as? [String: Data] ?? [:]
        serverDigests = defaults.dictionary(forKey: DefaultsKey.serverDigests) as? [String: String] ?? [:]
        // No engine yet: `trackedKeys` and the callbacks aren't set until
        // attach(), and the engine starts calling the delegate the moment it
        // exists. SyncService's first refresh starts it.
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    private func recordID(for key: String) -> CKRecord.ID {
        CKRecord.ID(recordName: key, zoneID: Self.zoneID)
    }

    /// The engine, started on first use.
    private func startedEngine() -> CKSyncEngine? {
        locked { () -> CKSyncEngine? in
            if let engine { return engine }
            guard !isStopped else { return nil }
            let saved = defaults.data(forKey: DefaultsKey.engineState)
                .flatMap { try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0) }
            let engine = CKSyncEngine(CKSyncEngine.Configuration(
                database: database, stateSerialization: saved, delegate: self))
            // Every launch, and harmless when it already exists: a zone that
            // another device's Reset deleted has to come back before anything
            // can be written into it.
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
            self.engine = engine
            return engine
        }
    }

    // MARK: - SyncTransport

    func data(forKey key: String) -> Data? { locked { cache[key] } }

    func set(_ data: Data, forKey key: String) {
        let digest = Self.digest(data)
        let isNew = locked { () -> Bool in
            outgoing[key] = data
            return serverDigests[key] != digest && inFlight[key]?.digest != digest
        }
        guard isNew, let engine = startedEngine() else { return }
        engine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID(for: key))])
    }

    /// Sends now rather than whenever the engine next gets round to it: the
    /// live day in particular is only worth anything if it's prompt.
    func synchronize() {
        guard let engine = startedEngine(), !engine.state.pendingRecordZoneChanges.isEmpty
                || !engine.state.pendingDatabaseChanges.isEmpty else { return }
        // One send at a time. A burst of changes — taking the day over,
        // say — started several at once, and overlapping sends can fail
        // with an error CloudKit's Swift layer traps on rather than throws
        // (the crash on Take over, Dec 3). Anything
        // asked for meanwhile goes in one more send once it's done.
        let starts = locked { () -> Bool in
            if isSending { sendsAgain = true; return false }
            isSending = true
            return true
        }
        guard starts else { return }
        Task {
            while true {
                do {
                    try await engine.sendChanges()
                } catch {
                    report("upload: \(Self.describe(error))", isError: Self.isFailure(error))
                }
                let again = locked { () -> Bool in
                    if sendsAgain, !isStopped { sendsAgain = false; return true }
                    isSending = false
                    sendsAgain = false
                    return false
                }
                guard again else { return }
            }
        }
    }

    func refresh() {
        Task { await fetchNow() }
    }

    /// Fetches and waits for it — for a push that wakes the app in the
    /// background, which has to say when it's done.
    func fetchNow() async {
        guard let engine = startedEngine() else { return }
        await readLegacyZoneOnce()
        // One fetch at a time, as with sends: overlapping ones can fail
        // with an error CloudKit's Swift layer traps on instead of throwing.
        let starts = locked { () -> Bool in
            if isFetching { fetchesAgain = true; return false }
            isFetching = true
            return true
        }
        guard starts else { return }
        while true {
            do {
                try await engine.fetchChanges()
            } catch {
                report("fetch: \(Self.describe(error))", isError: Self.isFailure(error))
            }
            let again = locked { () -> Bool in
                if fetchesAgain, !isStopped { fetchesAgain = false; return true }
                isFetching = false
                fetchesAgain = false
                return false
            }
            guard again else { return }
        }
    }

    func deleteAll() {
        let engine = locked { () -> CKSyncEngine? in
            isStopped = true
            cache.removeAll()
            outgoing.removeAll()
            systemFields.removeAll()
            serverDigests.removeAll()
            return self.engine
        }
        for key in [DefaultsKey.engineState, DefaultsKey.systemFields, DefaultsKey.serverDigests] {
            defaults.removeObject(forKey: key)
        }
        let legacyIDs = trackedKeys.map { CKRecord.ID(recordName: $0, zoneID: CKRecordZone.default().zoneID) }
        Task {
            await engine?.cancelOperations()
            do {
                // Deleting the zone takes every record in it, and tells the
                // other devices' engines to forget what they knew of it.
                _ = try await database.modifyRecordZones(saving: [], deleting: [Self.zoneID])
                _ = try await database.modifyRecords(saving: [], deleting: legacyIDs)
                report("cleared iCloud")
            } catch {
                report("clear failed: \(Self.describe(error))", isError: true)
            }
        }
    }

    /// Goes quiet for good: used when sync falls back to key-value storage,
    /// so this transport can't keep uploading behind the replacement's back.
    func stop() {
        let engine = locked { () -> CKSyncEngine? in
            isStopped = true
            return self.engine
        }
        Task { await engine?.cancelOperations() }
    }

    private var stopped: Bool { locked { isStopped } }

    // MARK: - CKSyncEngineDelegate

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        guard !stopped else { return }
        switch event {
        case .stateUpdate(let update):
            if let data = try? JSONEncoder().encode(update.stateSerialization) {
                defaults.set(data, forKey: DefaultsKey.engineState)
            }

        case .accountChange(let change):
            switch change.changeType {
            case .signIn:
                // Whatever this device holds belongs in the account it just
                // joined. A key with nothing to send is dropped at batch time.
                locked { serverDigests.removeAll() }
                saveRecordState()
                syncEngine.state.add(pendingRecordZoneChanges:
                    trackedKeys.map { .saveRecord(recordID(for: $0)) })
            case .signOut, .switchAccounts:
                // What we knew of the server described someone else's data.
                // Local data stays: the app works signed out, as it always has.
                forgetServer()
            @unknown default:
                break
            }

        case .fetchedDatabaseChanges(let changes):
            // Another device's Reset deleted the zone. Forget it; the next
            // save recreates it.
            if changes.deletions.contains(where: { $0.zoneID == Self.zoneID }) {
                forgetServer()
                syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
            }

        case .fetchedRecordZoneChanges(let changes):
            var changed: [String] = []
            for modification in changes.modifications {
                let record = modification.record
                guard record.recordID.zoneID == Self.zoneID,
                      let data = Self.blob(of: record) else { continue }
                if absorb(record, data: data) { changed.append(record.recordID.recordName) }
            }
            for deletion in changes.deletions where deletion.recordID.zoneID == Self.zoneID {
                let key = deletion.recordID.recordName
                locked {
                    systemFields[key] = nil
                    serverDigests[key] = nil
                }
            }
            saveRecordState()
            if !changed.isEmpty {
                await deliver(changed)
                report("fetched \(changed.count) record(s)")
            }

        case .didFetchChanges:
            report("up to date")

        case .sentRecordZoneChanges(let sent):
            await handleSent(sent, syncEngine: syncEngine)

        case .sentDatabaseChanges(let sent):
            if let failure = sent.failedZoneSaves.first, !Self.isTransient(failure.error) {
                report("zone: \(Self.describe(failure.error))", isError: true)
            }

        default:
            break
        }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext,
                                   syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        guard !stopped else { return nil }
        let scope = context.options.scope
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
        guard !changes.isEmpty else { return nil }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { [weak self] id in
            await self?.record(for: id)
        }
    }

    // MARK: - Records

    /// Builds the record to send for a key from what this device holds now.
    /// Nil — nothing to send — drops the pending change.
    private func record(for id: CKRecord.ID) async -> CKRecord? {
        let key = id.recordName
        let provider = payloadProvider
        let current = await MainActor.run { provider?(key) }
        guard let data = current ?? locked({ outgoing[key] }) else { return nil }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(key)-\(UUID().uuidString)")
        guard (try? data.write(to: url)) != nil else { return nil }

        let record = locked { () -> CKRecord in
            if let previous = inFlight[key] { try? FileManager.default.removeItem(at: previous.url) }
            inFlight[key] = (url, Self.digest(data))
            // The saved fields only if they're this record's: a batch must
            // hold exactly the records it asked for.
            if let saved = systemFields[key].flatMap(Self.unarchive), saved.recordID == id {
                return saved
            }
            return CKRecord(recordType: Self.recordType, recordID: id)
        }
        record["blob"] = CKAsset(fileURL: url)
        return record
    }

    private func handleSent(_ sent: CKSyncEngine.Event.SentRecordZoneChanges, syncEngine: CKSyncEngine) async {
        for record in sent.savedRecords {
            let key = record.recordID.recordName
            locked {
                systemFields[key] = Self.archive(record)
                if let upload = inFlight.removeValue(forKey: key) {
                    serverDigests[key] = upload.digest
                    try? FileManager.default.removeItem(at: upload.url)
                }
            }
        }

        var resend: [String] = []
        var conflicted: [String] = []
        var failure: CKError?
        for failed in sent.failedRecordSaves {
            let key = failed.record.recordID.recordName
            locked {
                if let upload = inFlight.removeValue(forKey: key) {
                    try? FileManager.default.removeItem(at: upload.url)
                }
            }
            switch failed.error.code {
            case .serverRecordChanged:
                // Another device saved first. Take its copy, merge it in,
                // and send the union on top of it.
                //
                // The copy the error carries never has its blob: CloudKit
                // doesn't download assets for it. This used to fall through
                // to forgetting the record's version tag, so every retry was
                // a fresh insert that collided again — and a fetch that had
                // already brought the newer version in had its tag wiped too,
                // leaving nothing newer to fetch. This device's sessions then
                // never reached the server. Fetch the record whole instead.
                // If that fails too, the tag stays as it was — never the
                // server's alone, which would send our copy over data we
                // haven't merged — and the retry collides and fetches again.
                if let server = await fetchWhole(failed.record.recordID),
                   absorb(server.record, data: server.data) {
                    conflicted.append(key)
                }
                resend.append(key)
            case .zoneNotFound, .userDeletedZone:
                locked { systemFields.removeAll() }
                syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
                resend.append(key)
            case .unknownItem:
                // Deleted on the server since we last saw it: save it afresh.
                locked { systemFields[key] = nil }
                resend.append(key)
            default:
                if Self.isTransient(failed.error) {
                    resend.append(key)
                } else if failure == nil {
                    failure = failed.error
                }
            }
        }
        saveRecordState()
        // Merged before re-queuing, so the record built for the retry is
        // the union rather than the copy that just lost.
        if !conflicted.isEmpty { await deliver(conflicted) }
        if !resend.isEmpty {
            syncEngine.state.add(pendingRecordZoneChanges: resend.map { .saveRecord(recordID(for: $0)) })
        }

        if let failure {
            report("upload failed: \(Self.describe(failure))", isError: true)
        } else if !sent.savedRecords.isEmpty {
            report("uploaded \(sent.savedRecords.count) record(s)")
        }
    }

    /// Takes a record the server holds as this device's latest knowledge of
    /// it. True when its blob is news.
    private func absorb(_ record: CKRecord, data: Data) -> Bool {
        let key = record.recordID.recordName
        return locked {
            systemFields[key] = Self.archive(record)
            serverDigests[key] = Self.digest(data)
            guard cache[key] != data else { return false }
            cache[key] = data
            return true
        }
    }

    /// The server's record and its blob, asset downloaded — what a conflict
    /// doesn't hand over.
    private func fetchWhole(_ id: CKRecord.ID) async -> (record: CKRecord, data: Data)? {
        guard let record = try? await database.record(for: id),
              let data = Self.blob(of: record) else { return nil }
        return (record, data)
    }

    private func deliver(_ keys: [String]) async {
        let handler = onExternalChange
        await MainActor.run { handler?(keys) }
    }

    private func forgetServer() {
        locked {
            systemFields.removeAll()
            serverDigests.removeAll()
            cache.removeAll()
        }
        saveRecordState()
    }

    private func saveRecordState() {
        let (fields, digests) = locked { (systemFields, serverDigests) }
        defaults.set(fields, forKey: DefaultsKey.systemFields)
        defaults.set(digests, forKey: DefaultsKey.serverDigests)
    }

    // MARK: - Moving off the default zone

    /// Picks up what a device still on an older build writes to the default
    /// zone, so the two keep meeting while they're on different versions.
    ///
    /// Only records written in the last month. Merging is safe because
    /// deletions travel as tombstones, but tombstones are compacted after 90
    /// days — and a record abandoned in the default zone would, past that,
    /// bring back anything deleted after it was last written. Once every
    /// device has moved over, these age out and this reads nothing.
    private func readLegacyZoneOnce() async {
        let keys = locked { () -> [String]? in
            guard !hasReadLegacyZone else { return nil }
            hasReadLegacyZone = true
            return trackedKeys
        }
        guard let keys, !keys.isEmpty else { return }
        let ids = keys.map { CKRecord.ID(recordName: $0, zoneID: CKRecordZone.default().zoneID) }
        guard let results = try? await database.records(for: ids) else { return }
        let cutoff = Date().addingTimeInterval(-30 * 24 * 60 * 60)
        var changed: [String] = []
        for (id, result) in results {
            guard case .success(let record) = result,
                  (record.modificationDate ?? .distantPast) > cutoff,
                  let data = Self.blob(of: record) else { continue }
            let key = id.recordName
            let isNews = locked { () -> Bool in
                guard cache[key] != data else { return false }
                cache[key] = data
                return true
            }
            if isNews { changed.append(key) }
        }
        if !changed.isEmpty {
            await deliver(changed)
            // The union has to reach the new zone too.
            if let engine = startedEngine() {
                engine.state.add(pendingRecordZoneChanges: changed.map { .saveRecord(recordID(for: $0)) })
            }
        }
    }

    // MARK: - Helpers

    private static func blob(of record: CKRecord) -> Data? {
        guard let asset = record["blob"] as? CKAsset, let url = asset.fileURL else { return nil }
        return try? Data(contentsOf: url)
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func archive(_ record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    private static func unarchive(_ data: Data) -> CKRecord? {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        return CKRecord(coder: coder)
    }

    private func report(_ message: String, isError: Bool = false) {
        let handler = onStatus
        Task { @MainActor in handler?(message, isError) }
    }

    /// Whether a thrown sync error counts against CloudKit. Not a partial
    /// failure: `sendChanges` throws one whenever any record in a batch
    /// failed, and the engine has already handed each of those to
    /// `handleSent` — a lost race, a zone not made yet — which resolves them
    /// and reports any that are real. Counting the summary as well tripped
    /// the key-value fallback on the very first launch.
    static func isFailure(_ error: Error) -> Bool {
        if (error as? CKError)?.code == .partialFailure { return false }
        return !isTransient(error)
    }

    /// Failures the engine waits out and retries by itself. Reported, but not
    /// as errors: a Mac waking from sleep before its Wi-Fi is back used to
    /// count three of these and abandon CloudKit for the rest of the launch.
    static func isTransient(_ error: Error) -> Bool {
        guard let ck = error as? CKError else { return false }
        switch ck.code {
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited,
             .zoneBusy, .notAuthenticated, .accountTemporarilyUnavailable, .operationCancelled:
            return true
        default:
            return false
        }
    }

    /// CKError codes say more than their localized text, which is usually
    /// just "the operation couldn't be completed". CloudKit also attaches a
    /// server-side reason for rejections — that string is the only thing that
    /// actually explains a `serverRejectedRequest`, so it's included verbatim.
    static func describe(_ error: Error) -> String {
        guard let ck = error as? CKError else { return error.localizedDescription }
        let detail = (ck.errorUserInfo["ServerErrorDescription"] as? String)
            ?? (ck.errorUserInfo[NSUnderlyingErrorKey] as? NSError)?.localizedDescription
        let suffix = detail.map { " — \($0)" } ?? ""
        switch ck.code {
        case .notAuthenticated: return "not signed into iCloud"
        case .networkUnavailable, .networkFailure: return "offline"
        case .quotaExceeded: return "iCloud storage full"
        case .permissionFailure: return "permission denied"
        case .unknownItem: return "no data yet"
        case .serverRejectedRequest: return "server rejected the request\(suffix)"
        case .badContainer: return "container not available"
        case .missingEntitlement: return "missing iCloud entitlement"
        case .zoneNotFound, .userDeletedZone: return "zone missing"
        case .partialFailure:
            // The summary says nothing; the first record's own error does.
            if let first = ck.partialErrorsByItemID?.values.first {
                return "partly failed: \(describe(first))"
            }
            return "partly failed"
        default: return "CKError \(ck.code.rawValue)\(suffix)"
        }
    }
}
#endif

#if canImport(CloudKit)
import CloudKit
import Foundation

/// CloudKit-backed sync, for when the payload outgrows key-value storage.
///
/// Deliberately the *same shape* as the KVS transport: one record per sync
/// key, holding an opaque blob. All the merge logic stays in the stores, so
/// swapping transports can't change what "newer wins" means.
///
/// The blob rides as a `CKAsset` (a file) rather than a `Data` field, because
/// CloudKit caps a record's non-asset fields at ~1MB — the very ceiling this
/// transport exists to escape. Assets have no practical limit.
final class CloudKitTransport: SyncTransport {
    static let containerID = "iCloud.com.mjgibson44.cadence"
    private static let recordType = "SyncBlob"

    var onExternalChange: (([String]) -> Void)?
    var trackedKeys: [String] = []
    /// Surfaced in Settings so a silent CloudKit failure is visible rather
    /// than looking like "sync just doesn't work". `isError` is kept separate
    /// because an upload succeeding right after a fetch failed would otherwise
    /// overwrite the failure and make it look fine.
    var onStatus: ((_ message: String, _ isError: Bool) -> Void)?

    /// Guards `cache`, `changeTags`, `pendingKeys` and `isPushing`.
    ///
    /// `refresh()` and `synchronize()` hand their work to `Task`, so the fetch
    /// and upload bodies run on the cooperative pool while the app keeps
    /// calling `data(forKey:)` and `set(_:forKey:)` from the main thread.
    /// Swift dictionaries are not safe under concurrent mutation, and this
    /// crashed on launch (SIGSEGV inside `Dictionary.subscript.setter`).
    /// Never held across an `await`: each async step snapshots what it needs,
    /// does its I/O unlocked, then applies the result.
    private let lock = NSLock()

    private let database: CKDatabase
    /// The **default** zone, not a custom one. A custom zone has to be created
    /// before it can be read, and fetching from one that the server doesn't
    /// consider ready fails as `serverRejectedRequest` wrapping
    /// `CKInternalErrorDomain 2000` — which is what the second device hit. The
    /// default zone always exists. The cost is no zone subscription, so pushes
    /// don't wake the app; sync still runs on launch, on foreground and after
    /// local edits, which is frequent enough for this app.
    private let zoneID = CKRecordZone.default().zoneID
    /// Last known blob per key, so `data(forKey:)` stays synchronous like the
    /// protocol requires. CloudKit itself is asynchronous.
    private var cache: [String: Data] = [:]
    /// Record change tags, needed to save without clobbering a newer server copy.
    private var changeTags: [String: CKRecord] = [:]
    private var pendingKeys: Set<String> = []
    private var isPushing = false

    init(container: CKContainer = CKContainer(identifier: CloudKitTransport.containerID)) {
        database = container.privateCloudDatabase
        // No fetch here: `trackedKeys` isn't populated until attach(), so an
        // init-time fetch would silently do nothing. SyncService refreshes.
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    // MARK: - SyncTransport

    func data(forKey key: String) -> Data? { locked { cache[key] } }

    func set(_ data: Data, forKey key: String) {
        locked {
            guard cache[key] != data else { return }
            cache[key] = data
            pendingKeys.insert(key)
        }
    }

    func synchronize() {
        Task { await flush() }
    }

    func refresh() {
        Task { await fetchAll() }
    }

    func deleteAll() {
        let ids = trackedKeys.map { CKRecord.ID(recordName: $0, zoneID: zoneID) }
        locked {
            cache.removeAll()
            changeTags.removeAll()
            pendingKeys.removeAll()
        }
        Task {
            do {
                _ = try await database.modifyRecords(saving: [], deleting: ids)
                report("cleared iCloud")
            } catch {
                report("clear failed: \(Self.describe(error))", isError: true)
            }
        }
    }

    private func report(_ message: String, isError: Bool = false) {
        Task { @MainActor in self.onStatus?(message, isError) }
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
        default: return "CKError \(ck.code.rawValue)\(suffix)"
        }
    }

    // MARK: - CloudKit

    /// Pulls every blob **by record id**.
    ///
    /// Not a `CKQuery`: an auto-created schema has no queryable index, so
    /// querying it is rejected outright (CKError 15, serverRejectedRequest).
    /// The record names are our own fixed sync keys, so fetching them directly
    /// sidesteps the schema entirely. Records that don't exist yet come back
    /// as per-id failures rather than throwing.
    func fetchAll() async {
        guard !trackedKeys.isEmpty else { return }
        let ids = trackedKeys.map { CKRecord.ID(recordName: $0, zoneID: zoneID) }
        do {
            let results = try await database.records(for: ids)
            var fetched: [String: (Data, CKRecord)] = [:]
            var missing = 0
            var failure: Error?
            for (id, result) in results {
                let record: CKRecord
                switch result {
                case .success(let found):
                    record = found
                case .failure(let error):
                    // A record nobody has written yet is expected; anything
                    // else is a real problem worth surfacing.
                    if (error as? CKError)?.code == .unknownItem {
                        missing += 1
                    } else if failure == nil {
                        failure = error
                    }
                    continue
                }
                guard let asset = record["blob"] as? CKAsset,
                      let url = asset.fileURL,
                      let data = try? Data(contentsOf: url) else { continue }
                fetched[id.recordName] = (data, record)
            }
            // One critical section for the whole batch, after the file reads:
            // `changed` has to be decided against the same cache it updates,
            // or a concurrent `set` could slip between the compare and the
            // write and lose an edit.
            let changed = locked { () -> [String] in
                var changed: [String] = []
                for (key, entry) in fetched {
                    changeTags[key] = entry.1
                    if cache[key] != entry.0 {
                        cache[key] = entry.0
                        changed.append(key)
                    }
                }
                return changed
            }
            if let failure {
                report("fetch failed: \(Self.describe(failure))", isError: true)
            } else if !changed.isEmpty {
                await MainActor.run { self.onExternalChange?(changed) }
                report("fetched \(changed.count) record(s)")
            } else if missing == ids.count {
                report("no data in iCloud yet")
            }
        } catch {
            report("fetch: \(Self.describe(error))", isError: true)
            // Deliberately does *not* upload. A device that can't read is
            // working from a stale copy, and publishing it overwrites the
            // other device's newer data — which is exactly how 54 deleted
            // habits came back. Edits stay queued until a read succeeds.
        }
    }

    /// Writes pending blobs, newest-wins on conflict — the stores have already
    /// merged, so our copy is the union.
    private func flush() async {
        // Claim the pending set atomically: two overlapping synchronize() calls
        // would otherwise both read it, both upload, and race on `changeTags`.
        let claimed: [String: (Data, CKRecord?)]? = locked {
            guard !isPushing, !pendingKeys.isEmpty else { return nil }
            isPushing = true
            var claimed: [String: (Data, CKRecord?)] = [:]
            for key in pendingKeys {
                guard let data = cache[key] else { continue }
                claimed[key] = (data, changeTags[key])
            }
            pendingKeys.removeAll()
            return claimed
        }
        guard let claimed else { return }
        defer { locked { isPushing = false } }

        var records: [CKRecord] = []
        var scratch: [URL] = []
        let keys = Set(claimed.keys)

        for (key, entry) in claimed {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(key)-\(UUID().uuidString)")
            guard (try? entry.0.write(to: url)) != nil else { continue }
            scratch.append(url)

            let record = entry.1
                ?? CKRecord(recordType: Self.recordType,
                            recordID: CKRecord.ID(recordName: key, zoneID: zoneID))
            record["blob"] = CKAsset(fileURL: url)
            records.append(record)
        }
        guard !records.isEmpty else {
            locked { pendingKeys.formUnion(keys) }
            return
        }

        do {
            let (saved, _) = try await database.modifyRecords(
                saving: records, deleting: [], savePolicy: .changedKeys
            )
            // `saved` holds one result per *attempted* record, failures
            // included, so its count is not a success count — reporting it as
            // one hid every upload failure behind "uploaded 4 record(s)".
            var succeeded = 0
            var failure: Error?
            locked {
                for (id, result) in saved {
                    switch result {
                    case .success(let record):
                        changeTags[id.recordName] = record
                        succeeded += 1
                    case .failure(let error):
                        if failure == nil { failure = error }
                    }
                }
                if failure != nil { pendingKeys.formUnion(keys) }
            }
            if let failure {
                report("upload failed (\(succeeded)/\(saved.count)): \(Self.describe(failure))",
                       isError: true)
            } else {
                report("uploaded \(succeeded) record(s)")
            }
        } catch {
            // Put them back so the next synchronize() retries.
            locked { pendingKeys.formUnion(keys) }
            report("upload failed: \(Self.describe(error))", isError: true)
        }
        for url in scratch { try? FileManager.default.removeItem(at: url) }
    }
}
#endif

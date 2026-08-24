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
        Task { await prepareZone() }
    }

    // MARK: - SyncTransport

    func data(forKey key: String) -> Data? { cache[key] }

    func set(_ data: Data, forKey key: String) {
        guard cache[key] != data else { return }
        cache[key] = data
        pendingKeys.insert(key)
    }

    func synchronize() {
        Task { await flush() }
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

    private func prepareZone() async {
        await fetchAll()
    }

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
            var changed: [String] = []
            var missing = 0
            for (id, result) in results {
                guard let record = try? result.get() else {
                    missing += 1        // not written by any device yet
                    continue
                }
                guard let asset = record["blob"] as? CKAsset,
                      let url = asset.fileURL,
                      let data = try? Data(contentsOf: url) else { continue }
                let key = id.recordName
                changeTags[key] = record
                if cache[key] != data {
                    cache[key] = data
                    changed.append(key)
                }
            }
            if !changed.isEmpty {
                await MainActor.run { self.onExternalChange?(changed) }
                report("fetched \(changed.count) record(s)")
            } else if missing == ids.count {
                report("no data in iCloud yet")
            }
        } catch {
            report("fetch: \(Self.describe(error))", isError: true)
            // A fetch failure shouldn't strand local edits: uploads use a
            // different path and may well still work.
            await flush()
        }
    }

    /// Writes pending blobs, newest-wins on conflict — the stores have already
    /// merged, so our copy is the union.
    private func flush() async {
        guard !isPushing, !pendingKeys.isEmpty else { return }
        isPushing = true
        defer { isPushing = false }

        let keys = pendingKeys
        pendingKeys.removeAll()
        var records: [CKRecord] = []
        var scratch: [URL] = []

        for key in keys {
            guard let data = cache[key] else { continue }
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(key)-\(UUID().uuidString)")
            guard (try? data.write(to: url)) != nil else { continue }
            scratch.append(url)

            let record = changeTags[key]
                ?? CKRecord(recordType: Self.recordType,
                            recordID: CKRecord.ID(recordName: key, zoneID: zoneID))
            record["blob"] = CKAsset(fileURL: url)
            records.append(record)
        }
        guard !records.isEmpty else { return }

        do {
            let (saved, _) = try await database.modifyRecords(
                saving: records, deleting: [], savePolicy: .changedKeys
            )
            for (id, result) in saved {
                if let record = try? result.get() { changeTags[id.recordName] = record }
            }
            report("uploaded \(saved.count) record(s)")
        } catch {
            // Put them back so the next synchronize() retries.
            pendingKeys.formUnion(keys)
            report("upload failed: \(Self.describe(error))", isError: true)
        }
        for url in scratch { try? FileManager.default.removeItem(at: url) }
    }
}
#endif

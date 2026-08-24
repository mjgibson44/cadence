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
    /// Surfaced in Settings so a silent CloudKit failure is visible rather
    /// than looking like "sync just doesn't work".
    var onStatus: ((String) -> Void)?

    private let database: CKDatabase
    private let zoneID = CKRecordZone.ID(zoneName: "CadenceSync", ownerName: CKCurrentUserDefaultName)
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

    private func report(_ message: String) {
        Task { @MainActor in self.onStatus?(message) }
    }

    /// CKError codes say more than their localized text, which is usually
    /// just "the operation couldn't be completed".
    static func describe(_ error: Error) -> String {
        guard let ck = error as? CKError else { return error.localizedDescription }
        switch ck.code {
        case .notAuthenticated: return "not signed into iCloud"
        case .networkUnavailable, .networkFailure: return "offline"
        case .quotaExceeded: return "iCloud storage full"
        case .permissionFailure: return "permission denied"
        case .unknownItem: return "no data yet"
        case .zoneNotFound, .userDeletedZone: return "zone missing"
        default: return "CKError \(ck.code.rawValue)"
        }
    }

    // MARK: - CloudKit

    private func prepareZone() async {
        do {
            _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
            await subscribeToChanges()
            await fetchAll()
        } catch {
            // Offline or not signed in: the app stays local-only and retries
            // on the next synchronize().
            report("zone setup failed: \(Self.describe(error))")
        }
    }

    /// One silent push subscription for the zone, so the other device's writes
    /// wake us instead of us polling.
    private func subscribeToChanges() async {
        let subscription = CKRecordZoneSubscription(zoneID: zoneID, subscriptionID: "cadence-zone")
        let info = CKSubscription.NotificationInfo()
        info.shouldSendContentAvailable = true
        subscription.notificationInfo = info
        _ = try? await database.modifySubscriptions(saving: [subscription], deleting: [])
    }

    /// Pulls every blob. Called on launch and when a push arrives — the data
    /// is small enough (a handful of records) that a full fetch is simpler and
    /// cheaper than tracking change tokens.
    func fetchAll() async {
        let query = CKQuery(recordType: Self.recordType, predicate: NSPredicate(value: true))
        do {
            let (results, _) = try await database.records(matching: query, inZoneWith: zoneID)
            var changed: [String] = []
            for (_, result) in results {
                guard let record = try? result.get(),
                      let asset = record["blob"] as? CKAsset,
                      let url = asset.fileURL,
                      let data = try? Data(contentsOf: url) else { continue }
                let key = record.recordID.recordName
                changeTags[key] = record
                if cache[key] != data {
                    cache[key] = data
                    changed.append(key)
                }
            }
            if !changed.isEmpty {
                await MainActor.run { self.onExternalChange?(changed) }
            }
        } catch {
            // A fresh container has no schema until the first save, so an
            // "unknown item" here is expected rather than a failure.
            report("fetch: \(Self.describe(error))")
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
            report("upload failed: \(Self.describe(error))")
        }
        for url in scratch { try? FileManager.default.removeItem(at: url) }
    }
}
#endif

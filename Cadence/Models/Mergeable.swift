import Foundation

/// A single syncable value wrapped with the metadata needed to merge two
/// devices' copies without a server arbitrating: when it last changed, and
/// whether it was deleted.
///
/// Deletes are **tombstones** rather than absences. If a delete were just a
/// missing key, a device that still had the old value would treat its copy as
/// newer information and resurrect it on the next merge.
struct Mergeable<Value: Codable & Equatable>: Codable, Equatable {
    var value: Value?
    var modified: Date
    /// True when this key was deleted; `value` is then meaningless.
    var isDeleted: Bool

    init(_ value: Value?, modified: Date = Date(), isDeleted: Bool = false) {
        self.value = value
        self.modified = modified
        self.isDeleted = isDeleted
    }

    static func tombstone(modified: Date = Date()) -> Mergeable {
        Mergeable(nil, modified: modified, isDeleted: true)
    }

    /// Live value, or nil when deleted.
    var resolved: Value? { isDeleted ? nil : value }

    // MARK: - Compact coding
    //
    // These records dominate the synced payload — there is one per habit per
    // day — so the field names are single letters and both `value` and the
    // deleted flag are omitted when they carry no information. The timestamp
    // keeps full precision: rounding it to seconds made edits made in quick
    // succession compare equal, and "newer wins" silently stopped working.
    private enum CodingKeys: String, CodingKey {
        case value = "v"
        case modified = "m"
        case isDeleted = "d"
    }

    /// The pre-compaction field names, written by builds before this change.
    /// Their dates came from Swift's default `Date` coding, which counts from
    /// 2001 rather than 1970 — decoding those as Unix time would place every
    /// record in 1995 and quietly invert every merge.
    private enum LegacyCodingKeys: String, CodingKey {
        case value, modified, isDeleted
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if container.contains(.modified) {
            value = try container.decodeIfPresent(Value.self, forKey: .value)
            modified = Date(timeIntervalSince1970: try container.decode(Double.self, forKey: .modified))
            isDeleted = try container.decodeIfPresent(Bool.self, forKey: .isDeleted) ?? false
            return
        }
        let legacy = try decoder.container(keyedBy: LegacyCodingKeys.self)
        value = try legacy.decodeIfPresent(Value.self, forKey: .value)
        modified = Date(timeIntervalSinceReferenceDate: try legacy.decode(Double.self, forKey: .modified))
        isDeleted = try legacy.decodeIfPresent(Bool.self, forKey: .isDeleted) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        // A tombstone's value is meaningless; don't pay to store it.
        if !isDeleted { try container.encodeIfPresent(value, forKey: .value) }
        try container.encode(modified.timeIntervalSince1970, forKey: .modified)
        if isDeleted { try container.encode(true, forKey: .isDeleted) }
    }
}

/// A keyed collection of mergeable records — the on-disk shape every store
/// now uses, so a future sync can merge per key instead of clobbering whole
/// files.
typealias MergeableMap<Value: Codable & Equatable> = [String: Mergeable<Value>]

enum Merge {
    /// Last-write-wins per key. Ties (equal timestamps) prefer the local copy,
    /// so merging is deterministic and idempotent — merging twice, or in either
    /// order, gives the same result.
    static func maps<Value: Codable & Equatable>(
        local: MergeableMap<Value>,
        remote: MergeableMap<Value>
    ) -> MergeableMap<Value> {
        var result = local
        for (key, incoming) in remote {
            guard let mine = result[key] else {
                result[key] = incoming
                continue
            }
            if incoming.modified > mine.modified {
                result[key] = incoming
            }
        }
        return result
    }

    /// Drops tombstones that are old enough that every device will have seen
    /// them, keeping files from growing without bound.
    static func compacted<Value: Codable & Equatable>(
        _ map: MergeableMap<Value>,
        olderThan cutoff: Date
    ) -> MergeableMap<Value> {
        map.filter { !($0.value.isDeleted && $0.value.modified < cutoff) }
    }
}

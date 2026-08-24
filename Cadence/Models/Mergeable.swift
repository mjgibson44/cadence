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

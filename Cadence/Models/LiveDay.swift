import Foundation

/// What the Mac is doing with today, for the phone to show: the plan for the
/// rest of the day and the session running now.
///
/// Read-only on the receiving end, and deliberately not merged. The Mac is the
/// only device that plans, so its copy is simply the truth and the latest one
/// wins. The phone never adopts the session as its own — two devices each
/// running one timer was tried and dropped (see docs/ios-mac-sync.md) — it
/// only draws it, as running elsewhere.
struct LiveDay: Codable, Equatable {
    /// The day it describes. A record from yesterday says nothing about today.
    var dayKey: String
    /// The plan's blocks, as the Mac's Today page lists them. Empty until the
    /// day has been started, and again once it has ended.
    var blocks: [PlannedBlock]
    /// The session running on the Mac, if any.
    var active: Session?

    /// Sorted keys, so the same day always encodes to the same bytes and an
    /// unchanged day is never uploaded twice.
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()
}

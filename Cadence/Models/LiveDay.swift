import Foundation

/// What the device running today is doing with it, for the user's other
/// devices to show: the plan for the rest of the day, the session running
/// now, and its sit/stand clock — and which device that is.
///
/// One device runs the day at a time. It alone plans, prompts, holds the
/// session and logs it; it publishes this whenever any of that changes, and
/// the others only draw it, as running elsewhere. Take over on another device
/// publishes a newer claim, and the one that held the day lets go when it
/// sees it — see `AppState.takeOverDay` and `AppState.receiveLiveDay`.
///
/// Replaced rather than merged: the latest claim is the truth. Records from
/// builds before the handover have no controller and no claim; they read as
/// the Mac's, beaten by any claim at all.
struct LiveDay: Codable, Equatable {
    /// The day it describes. A record from yesterday says nothing about today.
    var dayKey: String
    /// The plan's blocks, as the running device's Today page lists them.
    /// Empty until the day has been started, and again once it has ended.
    var blocks: [PlannedBlock]
    /// The session running there, if any.
    var active: Session?

    /// The install running the day — `DeviceIdentity.id`.
    var controllerId: String?
    var controllerKind: DeviceKind?
    /// When that device took the day: by starting it, starting a session, or
    /// Take over. The newer claim wins.
    var claimedAt: Date?
    /// The start of the session the claiming device took over with the day,
    /// if it took one. The device letting go drops that session unlogged —
    /// its new holder logs it — and logs anything else it was running.
    var adoptedStart: Date?
    /// The sit/stand clock, so the next device to take over carries on with
    /// the same phase rather than starting one.
    var posture: PostureState?
    /// Plan decisions made during the day that a replan has to honour: the
    /// anchors put back with Undo, those skipped, and a pause.
    var pins: [String: Date]?
    var skippedAnchors: [String]?
    var pausedUntil: Date?
    /// Handed back rather than held: the device that claimed the day stopped
    /// running days. Still a claim — so the device it took the day from lets
    /// go of what it took — but nobody's hold on the day.
    var released: Bool?

    init(dayKey: String, blocks: [PlannedBlock], active: Session?,
         controllerId: String? = nil, controllerKind: DeviceKind? = nil,
         claimedAt: Date? = nil, adoptedStart: Date? = nil,
         posture: PostureState? = nil, pins: [String: Date]? = nil,
         skippedAnchors: [String]? = nil, pausedUntil: Date? = nil, released: Bool? = nil) {
        self.dayKey = dayKey
        self.blocks = blocks
        self.active = active
        self.controllerId = controllerId
        self.controllerKind = controllerKind
        self.claimedAt = claimedAt
        self.adoptedStart = adoptedStart
        self.posture = posture
        self.pins = pins
        self.skippedAnchors = skippedAnchors
        self.pausedUntil = pausedUntil
        self.released = released
    }

    /// The device it came from, by kind — the Mac for a record too old to say.
    var deviceKind: DeviceKind { controllerKind ?? .mac }

    /// Sorted keys, so the same day always encodes to the same bytes and an
    /// unchanged day is never uploaded twice.
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()
}

/// This device's own claim on a day — kept on disk, so a relaunch still
/// knows it holds the day and which session it took over with it.
struct DayClaim: Codable, Equatable {
    var dayKey: String
    var at: Date
    /// The start of the session taken over from another device today, sent
    /// with every publish so that device knows not to log it — however long
    /// it was asleep before it heard.
    var adoptedStart: Date?
}

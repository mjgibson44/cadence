import Foundation

/// Where the app and the widget extension meet.
///
/// A widget runs in its own process, so it can see neither
/// `UserDefaults.standard` (keyed by bundle id, per container) nor
/// `~/Library/Application Support/Cadence/*.json` (inside the app's own
/// sandbox). One app-group container, and a single derived file in it, is the
/// whole of the shared surface.
enum SharedContainer {

    /// Same group, two spellings: a sandboxed macOS app needs the Team ID
    /// prefix on a group identifier and iOS does not. Resolved once here so no
    /// call site has to remember.
    #if os(macOS)
    static let appGroup = "YP8F3MJ2Y3.group.com.mjgibson44.cadence"
    #else
    static let appGroup = "group.com.mjgibson44.cadence"
    #endif

    /// Nil when this process has no app-group entitlement — which is the
    /// normal case on macOS today: the Mac ships the menu bar popover, which
    /// runs in-process and needs nothing shared. Every writer treats nil as
    /// "nothing to publish" rather than as an error.
    static var directory: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }

    /// The one file in it. Derived, disposable, rebuilt from the stores on
    /// every publish — so it never needs a migration and can never be the
    /// reason data is lost.
    static var snapshotURL: URL? {
        directory?.appendingPathComponent("widget-snapshot.json")
    }
}

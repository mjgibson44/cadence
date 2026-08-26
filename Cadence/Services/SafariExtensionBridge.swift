#if os(macOS)
import Foundation
import SafariServices

/// Whether Safari is actually running Cadence's blocker.
enum SafariExtensionStatus: Equatable {
    /// Enabled in Safari — blocking works.
    case enabled
    /// Installed but switched off in Safari Settings → Extensions.
    case disabled
    /// Safari can't see the extension at all. Normally means the app is
    /// running from somewhere Safari doesn't scan, like a build directory.
    case notFound
    /// Not asked yet, or the query failed.
    case unknown
}

/// Talks to the Safari web extension bundled inside the app.
///
/// The extension does the blocking itself, entirely inside Safari, reading
/// the session from the same control endpoint the Chrome extension polls.
/// So there is nothing here to enforce with — only to report whether Safari
/// has the extension switched on, and to send the user somewhere they can
/// switch it on.
///
/// This replaces driving Safari over Apple Events. That approach needed a
/// sandbox temporary exception to send events at all, could only see
/// top-level tabs (so subresources and iframes went unblocked), and let a
/// blocked page render for up to two seconds before redirecting it. Its worst
/// property was silence: the sandbox denied the events in the kernel before
/// TCC was ever consulted, so no permission prompt appeared, and blocking
/// failed with the app reporting nothing wrong.
enum SafariExtensionBridge {
    static let identifier = "com.mjgibson44.cadence.SafariExtension"

    /// Asks Safari whether the extension is on. Answers on the main queue.
    static func refreshState(_ completion: @escaping (SafariExtensionStatus) -> Void) {
        SFSafariExtensionManager.getStateOfSafariExtension(withIdentifier: identifier) { state, error in
            let status: SafariExtensionStatus
            if let state {
                status = state.isEnabled ? .enabled : .disabled
            } else if error != nil {
                // Safari reports an extension it has never seen as an error
                // rather than a disabled state.
                status = .notFound
            } else {
                status = .unknown
            }
            DispatchQueue.main.async { completion(status) }
        }
    }

    /// Opens Safari's own extension settings, on Cadence's entry. The switch
    /// is Safari's to throw — there is no API to enable an extension for the
    /// user, by design.
    static func openSettings() {
        SFSafariApplication.showPreferencesForExtension(withIdentifier: identifier)
    }
}

#else
import Foundation

/// iOS builds don't ship the Safari extension; the stub keeps
/// ``WebsiteBlocker``'s call sites platform-free.
enum SafariExtensionStatus: Equatable {
    case enabled, disabled, notFound, unknown
}

enum SafariExtensionBridge {
    static func refreshState(_ completion: @escaping (SafariExtensionStatus) -> Void) {
        completion(.unknown)
    }
    static func openSettings() {}
}
#endif

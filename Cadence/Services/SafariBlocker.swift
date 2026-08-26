#if os(macOS)
import AppKit
import Foundation

/// Whether Cadence is allowed to drive Safari over Apple Events.
enum SafariAutomationStatus: Equatable {
    /// Permission granted — blocking works.
    case granted
    /// User declined in the TCC prompt, or turned Cadence off in System Settings.
    case denied
    /// Never asked. The prompt appears the first time we talk to Safari.
    case notDetermined
    /// Safari isn't running, so macOS can't tell us anything yet.
    case safariNotRunning
    case unknown
}

/// Enforces the blocklist in Safari.
///
/// Safari has no equivalent of Chrome's "load unpacked" flow — a Safari Web
/// Extension has to ship as a signed app-extension target inside the app — so
/// instead of an extension Cadence drives Safari over Apple Events. While a
/// session is active it walks the open tabs every couple of seconds and points
/// any tab sitting on a blocked host at the local blocked page.
///
/// Coarser than the Chrome extension: it only sees top-level tabs, so
/// subresources and iframes aren't blocked, and a blocked page renders for a
/// moment before the tab is redirected.
final class SafariBlocker: @unchecked Sendable {
    static let safariBundleID = "com.apple.Safari"

    private static let pollInterval: TimeInterval = 2

    private let queue = DispatchQueue(label: "com.cadence.safariBlocker", qos: .utility)
    private let redirectBase: String

    // All of the following are touched on `queue` only.
    private var timer: DispatchSourceTimer?
    private var domains: [String] = []
    private var compiled: NSAppleScript?
    private var lastLoggedErrorCode: Int?

    init(redirectBase: String) {
        self.redirectBase = redirectBase
    }

    // MARK: - Lifecycle

    /// Begin enforcing `domains` in Safari. Safe to call again mid-session to
    /// pick up an edited blocklist.
    func start(domains: [String]) {
        queue.async {
            guard self.domains != domains || self.timer == nil else { return }
            self.domains = domains
            self.compiled = nil
            guard self.timer == nil else {
                self.enforce()
                return
            }
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now(), repeating: Self.pollInterval, leeway: .milliseconds(500))
            timer.setEventHandler { [weak self] in self?.enforce() }
            self.timer = timer
            timer.resume()
        }
    }

    /// Stop enforcing. Tabs already on the blocked page send themselves back to
    /// where they came from once they see the session go inactive.
    func stop() {
        queue.async {
            self.timer?.cancel()
            self.timer = nil
            self.domains = []
            self.compiled = nil
        }
    }

    // MARK: - Enforcement

    private func enforce() {
        guard !domains.isEmpty else { return }
        // Never talk to Safari when it isn't running — `tell application` would
        // launch it, which is the opposite of helpful during a focus session.
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: Self.safariBundleID).isEmpty else { return }

        if compiled == nil {
            compiled = NSAppleScript(source: Self.source(domains: domains, redirectBase: redirectBase))
        }
        guard let script = compiled else { return }

        var error: NSDictionary?
        script.executeAndReturnError(&error)

        if let error {
            let code = error[NSAppleScript.errorNumber] as? Int ?? 0
            // Poll errors repeat every tick; only log when the reason changes.
            if code != lastLoggedErrorCode {
                lastLoggedErrorCode = code
                NSLog("[Cadence] Safari blocking failed (\(code)): \(error[NSAppleScript.errorMessage] as? String ?? "unknown")")
            }
        } else {
            lastLoggedErrorCode = nil
        }
    }

    /// Builds the per-tick script. Host matching happens in AppleScript so the
    /// whole sweep is a single Apple Event round trip.
    static func source(domains: [String], redirectBase: String) -> String {
        let list = domains.map { "\"\(escape($0))\"" }.joined(separator: ", ")
        return """
        on cadenceHost(u)
            set savedDelimiters to AppleScript's text item delimiters
            try
                set AppleScript's text item delimiters to "://"
                set parts to text items of u
                if (count of parts) < 2 then error
                set remainder to item 2 of parts
                set AppleScript's text item delimiters to "/"
                set h to item 1 of text items of remainder
                set AppleScript's text item delimiters to "@"
                set userParts to text items of h
                set h to item (count of userParts) of userParts
                set AppleScript's text item delimiters to ":"
                set h to item 1 of text items of h
                set AppleScript's text item delimiters to savedDelimiters
                return h
            on error
                set AppleScript's text item delimiters to savedDelimiters
                return ""
            end try
        end cadenceHost

        set blockedDomains to {\(list)}
        set redirectBase to "\(escape(redirectBase))"

        tell application id "\(safariBundleID)"
            repeat with w in windows
                try
                    repeat with t in tabs of w
                        try
                            set u to URL of t
                            if u is not missing value then
                                set h to my cadenceHost(u as text)
                                if h is not "" then
                                    repeat with entry in blockedDomains
                                        set d to entry as text
                                        if h is d or h ends with ("." & d) then
                                            set URL of t to (redirectBase & "?site=" & h & "&url=" & (u as text))
                                            exit repeat
                                        end if
                                    end repeat
                                end if
                            end if
                        end try
                    end repeat
                end try
            end repeat
        end tell
        """
    }

    private static func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    // MARK: - Permission

    /// Current Automation permission, without prompting.
    static func automationStatus() -> SafariAutomationStatus {
        permission(askUserIfNeeded: false)
    }

    /// Triggers the macOS Automation prompt if it hasn't been shown yet.
    /// Blocks until the user answers — call off the main thread.
    static func requestAutomationAccess() -> SafariAutomationStatus {
        permission(askUserIfNeeded: true)
    }

    /// Opens System Settings → Privacy & Security → Automation, for when the
    /// user has already said no and the prompt won't come back.
    static func openAutomationSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") else { return }
        NSWorkspace.shared.open(url)
    }

    static var isSafariRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: safariBundleID).isEmpty
    }

    private static func permission(askUserIfNeeded: Bool) -> SafariAutomationStatus {
        // Address Safari by pid rather than bundle id. macOS answers a
        // bundle-id descriptor for Safari with procNotFound — "no application
        // found for address descriptor", because Safari ships from a Cryptex
        // volume — so this check could only ever report a false "Safari isn't
        // running", the prompt was never requested, and blocking failed for
        // whole sessions with the app believing nothing was wrong.
        guard let safari = NSRunningApplication
            .runningApplications(withBundleIdentifier: safariBundleID).first
        else { return .safariNotRunning }

        guard let target = NSAppleEventDescriptor(
            processIdentifier: safari.processIdentifier
        ).aeDesc else { return .unknown }

        switch AEDeterminePermissionToAutomateTarget(target, typeWildCard, typeWildCard, askUserIfNeeded) {
        case noErr: return .granted
        case -1743: return .denied              // errAEEventNotPermitted
        case -1744: return .notDetermined       // errAEEventWouldRequireUserConsent
        // Safari's absence is already handled above, so a live target that
        // still can't be reached is a refusal, not a closed browser.
        case -600: return .denied               // procNotFound
        default: return .unknown
        }
    }
}

#else
import Foundation

/// iOS can't drive other apps over Apple Events, so Safari blocking doesn't
/// exist there. This stub keeps WebsiteBlocker's call sites platform-free.
enum SafariAutomationStatus: Equatable {
    case granted, denied, notDetermined, safariNotRunning, unknown
}

struct SafariBlocker {
    init(redirectBase: String) {}
    func start(domains: [String]) {}
    func stop() {}
    static func automationStatus() -> SafariAutomationStatus { .unknown }
    static func requestAutomationAccess() -> SafariAutomationStatus { .unknown }
    static func openAutomationSettings() {}
}
#endif

import Foundation
import Network
import Observation

/// Owns the user's website blocklist and publishes the session state that
/// enforces it.
///
/// Both browsers are handled the same way now: a tiny HTTP endpoint on
/// 127.0.0.1 reports whether a session is running and what's on the list, and
/// an extension in each browser turns that into local block rules. Chrome's
/// loads unpacked from `chrome-extension/`; Safari's ships as an app
/// extension inside the app bundle and is enabled in Safari's own settings.
///
/// Either way: no /etc/hosts edits, no admin prompts, and nothing driving
/// another app over Apple Events.
@Observable
final class WebsiteBlocker {
    /// Port the local control server binds to. Hard-coded so both extensions
    /// can address it without configuration.
    static let port: UInt16 = 53117

    private(set) var blockedSites: [String] = []
    /// Sites on the list the user has toggled off in Settings — kept on the
    /// list but not enforced.
    private(set) var disabledSites: Set<String> = []
    private(set) var isSessionActive: Bool = false
    /// A break is running: the extensions get the work list instead of the
    /// distraction list, so a break stays a break.
    private(set) var isBreakActive: Bool = false
    /// Work sites, blocked during a Break. Separate from `blockedSites`,
    /// which is blocked while working.
    private(set) var breakSites: [String] = []
    private(set) var serverRunning: Bool = false
    /// Session typeIds that should trigger blocking when active.
    /// Defaults to Focus + meetings on a fresh install.
    private(set) var blockingTypeIds: Set<String> = []
    /// Whether Safari has Cadence's extension switched on. Surfaced in
    /// Settings, because a disabled extension means Safari blocks nothing and
    /// the app has no way to tell from the blocklist alone.
    private(set) var safariExtension: SafariExtensionStatus = .unknown

    private static let defaultsKey = "cadence.blockedSites"
    private static let disabledSitesKey = "cadence.disabledSites"
    private static let breakSitesKey = "cadence.breakSites"
    private static let blockingTypesKey = "cadence.blockingTypeIds"
    private static let meetingFocusBlockingMigrationKey = "cadence.blockingMeetingFocusMigrated"
    private let server: LocalControlServer

    /// The sites actually enforced: the list minus any toggled off.
    var activeSites: [String] {
        blockedSites.filter { !disabledSites.contains($0) }
    }

    /// Shipped with the app so blocking is useful before any setup; the list
    /// is fully editable in Settings.
    static let starterSites = ["facebook.com", "reddit.com", "instagram.com", "youtube.com", "x.com"]

    /// Where work happens, for most people who'd want this — kept out of
    /// reach for the five minutes a break lasts.
    static let starterBreakSites = ["github.com", "linear.app", "mail.google.com", "docs.google.com",
                                    "slack.com", "notion.so", "figma.com"]

    init() {
        blockedSites = UserDefaults.standard.stringArray(forKey: Self.defaultsKey) ?? Self.starterSites
        disabledSites = Set(UserDefaults.standard.stringArray(forKey: Self.disabledSitesKey) ?? [])
        breakSites = UserDefaults.standard.stringArray(forKey: Self.breakSitesKey) ?? Self.starterBreakSites
        let needsDefaultBlockingTypes = UserDefaults.standard.object(forKey: Self.blockingTypesKey) == nil
        if needsDefaultBlockingTypes {
            blockingTypeIds = ["focus", "meeting", "meeting_focus"]
        } else {
            blockingTypeIds = Set(UserDefaults.standard.stringArray(forKey: Self.blockingTypesKey) ?? [])
        }
        server = LocalControlServer(port: Self.port)
        // One-time migration: Meeting Focus blocks websites by default, just
        // like Focus, for anyone upgrading from before it existed.
        if !needsDefaultBlockingTypes,
           !UserDefaults.standard.bool(forKey: Self.meetingFocusBlockingMigrationKey) {
            blockingTypeIds.insert("meeting_focus")
        }
        UserDefaults.standard.set(true, forKey: Self.meetingFocusBlockingMigrationKey)
        if needsDefaultBlockingTypes || blockingTypeIds.contains("meeting_focus") {
            UserDefaults.standard.set(Array(blockingTypeIds), forKey: Self.blockingTypesKey)
        }
        server.stateProvider = { [weak self] in
            guard let self else { return ControlState(active: false, sites: []) }
            return ControlState(active: self.isSessionActive || self.isBreakActive,
                                sites: self.isBreakActive ? self.breakSites : self.activeSites)
        }
        startServer()
    }

    deinit {
        server.stop()
    }

    // MARK: - List management

    func addSite(_ site: String) {
        guard let normalized = Self.normalize(site),
              !blockedSites.contains(normalized) else { return }
        blockedSites.append(normalized)
        persist()
    }

    func removeSite(_ site: String) {
        blockedSites.removeAll { $0 == site }
        disabledSites.remove(site)
        persist()
    }

    func isSiteEnabled(_ site: String) -> Bool {
        !disabledSites.contains(site)
    }

    func setSiteEnabled(_ enabled: Bool, site: String) {
        if enabled {
            disabledSites.remove(site)
        } else {
            disabledSites.insert(site)
        }
        persist()
    }

    /// Should sessions of this typeId trigger website blocking?
    func shouldBlock(typeId: String) -> Bool {
        blockingTypeIds.contains(typeId)
    }

    func setBlocking(_ enabled: Bool, for typeId: String) {
        if enabled {
            blockingTypeIds.insert(typeId)
        } else {
            blockingTypeIds.remove(typeId)
        }
        UserDefaults.standard.set(Array(blockingTypeIds), forKey: Self.blockingTypesKey)
    }

    func addBreakSite(_ site: String) {
        guard let normalized = Self.normalize(site), !breakSites.contains(normalized) else { return }
        breakSites.append(normalized)
        persist()
    }

    func removeBreakSite(_ site: String) {
        breakSites.removeAll { $0 == site }
        persist()
    }

    private func persist() {
        UserDefaults.standard.set(breakSites, forKey: Self.breakSitesKey)
        UserDefaults.standard.set(blockedSites, forKey: Self.defaultsKey)
        UserDefaults.standard.set(Array(disabledSites), forKey: Self.disabledSitesKey)
        // Editing the list mid-session takes effect on each extension's next
        // poll of the control endpoint; both read `activeSites` from there,
        // so there is nothing to push.
    }

    static func normalize(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let range = s.range(of: "://") { s.removeSubrange(s.startIndex..<range.upperBound) }
        if let slash = s.firstIndex(of: "/") { s = String(s[..<slash]) }
        if s.hasPrefix("www.") { s.removeFirst(4) }
        guard !s.isEmpty, s.contains("."), !s.contains(" ") else { return nil }
        return s
    }

    // MARK: - Session lifecycle

    /// Mark blocking as active. Both extensions pick it up on their next
    /// poll of the control endpoint.
    func activate() {
        isSessionActive = true
        isBreakActive = false
        // Check at the one moment the answer matters. A Safari extension the
        // user never switched on blocks nothing, and the blocklist in
        // Settings looks identical either way.
        refreshSafariExtensionState()
    }

    /// Mark blocking as inactive. The next poll clears each browser's rules.
    func deactivate() {
        isSessionActive = false
        isBreakActive = false
    }

    /// Blocks the work list for the length of a break.
    func activateBreak() {
        isSessionActive = false
        isBreakActive = true
        refreshSafariExtensionState()
    }

    // MARK: - Safari extension

    /// Refresh ``safariExtension`` from Safari.
    func refreshSafariExtensionState() {
        SafariExtensionBridge.refreshState { [weak self] status in
            self?.safariExtension = status
        }
    }

    /// Open Safari's extension settings so the user can switch it on. macOS
    /// deliberately offers no way to enable an extension on their behalf.
    func openSafariExtensionSettings() {
        SafariExtensionBridge.openSettings()
    }

    // MARK: - Server

    /// The Mac's alone: the browsers asking are on the Mac, and a phone has
    /// none to ask it. The iOS simulator shares the Mac's network, so an iOS
    /// build listening here took the port from the Mac app, and both
    /// blockers quietly asked the wrong app. Not under tests either, which
    /// run while the real app may need the port.
    private func startServer() {
        #if os(macOS)
        guard !SyncService.isRunningTests else { return }
        server.onRunningChange = { [weak self] running in
            DispatchQueue.main.async { self?.serverRunning = running }
        }
        server.start()
        #endif
    }
}

struct ControlState: Codable, Sendable {
    let active: Bool
    let sites: [String]
}

/// Minimal HTTP server with a single reply: a JSON snapshot of the session
/// for whichever extension asked. Every path gets it.
final class LocalControlServer: @unchecked Sendable {
    private let port: UInt16
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.cadence.localControl", qos: .utility)

    var stateProvider: () -> ControlState = { ControlState(active: false, sites: []) }
    /// Told whenever the listener comes up or goes down.
    var onRunningChange: ((Bool) -> Void)?
    /// False once stopped on purpose, so a retry doesn't bring it back.
    private var wantsRunning = false

    /// How long to wait before trying the port again. Something else holding
    /// it — a copy of the app still quitting, another build — usually lets
    /// go within seconds, and nothing blocks until it's ours.
    private static let retryDelay: TimeInterval = 5

    init(port: UInt16) {
        self.port = port
    }

    /// Starts listening, and keeps trying until it can: a port that's taken
    /// when the app launches used to leave it without a server, silently,
    /// for as long as it ran.
    func start() {
        queue.async { [weak self] in
            self?.wantsRunning = true
            self?.listen()
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.wantsRunning = false
            self?.listener?.cancel()
            self?.listener = nil
        }
    }

    private func listen() {
        guard wantsRunning, listener == nil else { return }
        let params = NWParameters.tcp
        params.acceptLocalOnly = true
        guard let nwPort = NWEndpoint.Port(rawValue: port),
              let listener = try? NWListener(using: params, on: nwPort) else {
            retry()
            return
        }
        listener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.onRunningChange?(true)
            case .failed(let error):
                NSLog("[Cadence] LocalControlServer failed: \(error) — retrying")
                listener.cancel()
                self.listener = nil
                self.onRunningChange?(false)
                self.retry()
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    private func retry() {
        queue.asyncAfter(deadline: .now() + Self.retryDelay) { [weak self] in
            self?.listen()
        }
    }

    /// One route. Both extensions ask the same question — is a session
    /// running, and what's on the list — and render their own block page from
    /// the answer, so anything that isn't the state endpoint still gets it.
    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        // Read up to 8KB — enough for any request line these two clients send.
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self else { connection.cancel(); return }
            let body = (try? JSONEncoder().encode(self.stateProvider()))
                ?? Data("{\"active\":false,\"sites\":[]}".utf8)
            let response = Self.httpResponse(body: body, contentType: "application/json")
            connection.send(content: response, completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
    }

    private static func httpResponse(body: Data, contentType: String) -> Data {
        let header = """
        HTTP/1.1 200 OK\r
        Content-Type: \(contentType)\r
        Access-Control-Allow-Origin: *\r
        Cache-Control: no-store\r
        Content-Length: \(body.count)\r
        Connection: close\r
        \r

        """
        var response = Data(header.utf8)
        response.append(body)
        return response
    }

}

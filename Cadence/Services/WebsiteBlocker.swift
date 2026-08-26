import Foundation
import Network
import Observation

/// Owns the user's website blocklist and enforces it in two ways:
///
/// - **Chrome**: exposes the current session state over a tiny HTTP endpoint on
///   127.0.0.1 that the bundled extension polls and turns into local block rules.
/// - **Safari**: drives Safari over Apple Events via ``SafariBlocker``, since
///   Safari has no unpacked-extension flow to install into.
///
/// Either way: no /etc/hosts edits, no admin prompts.
@Observable
final class WebsiteBlocker {
    /// Port the local control server binds to. Hard-coded so the Chrome
    /// extension can address it without configuration.
    static let port: UInt16 = 53117

    /// Where Safari tabs on a blocked host get sent.
    static var blockedPageURL: String { "http://127.0.0.1:\(port)/blocked" }

    private(set) var blockedSites: [String] = []
    /// Sites on the list the user has toggled off in Settings — kept on the
    /// list but not enforced.
    private(set) var disabledSites: Set<String> = []
    private(set) var isSessionActive: Bool = false
    private(set) var serverRunning: Bool = false
    /// Session typeIds that should trigger blocking when active.
    /// Defaults to Focus + meetings on a fresh install.
    private(set) var blockingTypeIds: Set<String> = []
    /// Whether macOS lets Cadence control Safari. Surfaced in Settings.
    private(set) var safariAccess: SafariAutomationStatus = .unknown

    private static let defaultsKey = "cadence.blockedSites"
    private static let disabledSitesKey = "cadence.disabledSites"
    private static let blockingTypesKey = "cadence.blockingTypeIds"
    private static let meetingFocusBlockingMigrationKey = "cadence.blockingMeetingFocusMigrated"
    private let server: LocalControlServer
    private let safari = SafariBlocker(redirectBase: WebsiteBlocker.blockedPageURL)

    /// The sites actually enforced: the list minus any toggled off.
    var activeSites: [String] {
        blockedSites.filter { !disabledSites.contains($0) }
    }

    /// Shipped with the app so blocking is useful before any setup; the list
    /// is fully editable in Settings.
    static let starterSites = ["facebook.com", "reddit.com", "instagram.com", "youtube.com", "x.com"]

    init() {
        blockedSites = UserDefaults.standard.stringArray(forKey: Self.defaultsKey) ?? Self.starterSites
        disabledSites = Set(UserDefaults.standard.stringArray(forKey: Self.disabledSitesKey) ?? [])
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
            return ControlState(active: self.isSessionActive, sites: self.activeSites)
        }
        startServer()
    }

    deinit {
        safari.stop()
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

    private func persist() {
        UserDefaults.standard.set(blockedSites, forKey: Self.defaultsKey)
        UserDefaults.standard.set(Array(disabledSites), forKey: Self.disabledSitesKey)
        // Editing the list mid-session should take effect right away. Chrome
        // picks it up on its next poll; Safari needs a fresh script.
        if isSessionActive {
            safari.start(domains: activeSites)
        }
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

    /// Mark blocking as active. The next Chrome extension poll picks it up;
    /// Safari starts getting swept immediately.
    func activate() {
        isSessionActive = true
        safari.start(domains: activeSites)
        // Ask now, at the one moment the answer matters. Nothing used to
        // trigger the macOS Automation prompt at all, so whether Safari
        // blocking worked came down to whether a grant happened to exist for
        // this build of the app — and when it didn't, the sweep failed
        // silently for the whole session.
        ensureSafariAccess()
    }

    /// Refreshes the Automation grant, asking macOS for it whenever we don't
    /// already have it.
    ///
    /// Deliberately not gated on `.notDetermined`. macOS reports an
    /// un-granted Safari as procNotFound rather than "would require consent",
    /// so gating on the tidy answer meant the prompt was never requested at
    /// all. Asking is cheap and macOS shows the dialog at most once; if it
    /// won't, the status still lands in Settings.
    func ensureSafariAccess() {
        DispatchQueue.global(qos: .userInitiated).async {
            var status = SafariBlocker.automationStatus()
            if status != .granted {
                status = SafariBlocker.requestAutomationAccess()
            }
            DispatchQueue.main.async { self.safariAccess = status }
        }
    }

    /// Mark blocking as inactive. The next extension poll clears the rules, and
    /// Safari tabs parked on the blocked page navigate themselves back.
    func deactivate() {
        isSessionActive = false
        safari.stop()
    }

    // MARK: - Safari permission

    /// Refresh ``safariAccess`` without prompting.
    func refreshSafariAccess() {
        DispatchQueue.global(qos: .userInitiated).async {
            let status = SafariBlocker.automationStatus()
            DispatchQueue.main.async { self.safariAccess = status }
        }
    }

    /// Show the macOS Automation prompt, or send the user to System Settings if
    /// they've already declined and the prompt won't reappear.
    func requestSafariAccess() {
        if safariAccess == .denied {
            SafariBlocker.openAutomationSettings()
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let status = SafariBlocker.requestAutomationAccess()
            DispatchQueue.main.async { self.safariAccess = status }
        }
    }

    // MARK: - Server

    private func startServer() {
        do {
            try server.start()
            serverRunning = true
        } catch {
            serverRunning = false
        }
    }
}

struct ControlState: Codable, Sendable {
    let active: Bool
    let sites: [String]
}

/// Minimal HTTP server with two routes: `/state` returns a JSON snapshot for
/// the Chrome extension, `/blocked` serves the block screen that Safari tabs
/// get redirected to. Anything else falls through to `/state`.
final class LocalControlServer: @unchecked Sendable {
    private let port: UInt16
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.cadence.localControl", qos: .utility)

    var stateProvider: () -> ControlState = { ControlState(active: false, sites: []) }

    init(port: UInt16) {
        self.port = port
    }

    func start() throws {
        guard listener == nil else { return }
        let params = NWParameters.tcp
        params.acceptLocalOnly = true
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw NSError(domain: "Cadence.LocalControlServer", code: 1)
        }
        let listener = try NWListener(using: params, on: nwPort)
        listener.stateUpdateHandler = { state in
            if case let .failed(error) = state {
                NSLog("[Cadence] LocalControlServer failed: \(error)")
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        // Read up to 8KB — enough for any request line these two clients send.
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self else { connection.cancel(); return }
            let target = Self.requestTarget(from: data)
            let response: Data
            if target.path == "/blocked" {
                let page = BlockedPage.html(
                    site: Self.queryValue("site", in: target.query),
                    returnURL: Self.returnURL(in: target.query)
                )
                response = Self.httpResponse(body: Data(page.utf8), contentType: "text/html; charset=utf-8")
            } else {
                let body = (try? JSONEncoder().encode(self.stateProvider()))
                    ?? Data("{\"active\":false,\"sites\":[]}".utf8)
                response = Self.httpResponse(body: body, contentType: "application/json")
            }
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

    /// Pulls the path and query out of the request line ("GET /blocked?x=1 HTTP/1.1").
    static func requestTarget(from data: Data?) -> (path: String, query: String) {
        guard let data, let text = String(data: data, encoding: .utf8),
              let line = text.split(separator: "\r\n", maxSplits: 1, omittingEmptySubsequences: false).first
        else { return ("/state", "") }
        let fields = line.split(separator: " ")
        guard fields.count >= 2 else { return ("/state", "") }
        let target = String(fields[1])
        guard let mark = target.firstIndex(of: "?") else { return (target, "") }
        return (String(target[..<mark]), String(target[target.index(after: mark)...]))
    }

    static func queryValue(_ name: String, in query: String) -> String? {
        for pair in query.split(separator: "&") {
            guard let equals = pair.firstIndex(of: "=") else { continue }
            guard pair[..<equals] == name else { continue }
            return percentDecoded(String(pair[pair.index(after: equals)...]))
        }
        return nil
    }

    /// `url` is deliberately the last parameter and is *not* percent-encoded —
    /// AppleScript has no encoder worth the trouble — so take the rest of the
    /// query string verbatim rather than splitting it on the original URL's own
    /// `&` separators.
    static func returnURL(in query: String) -> String? {
        guard let range = query.range(of: "url=") else { return nil }
        let isParameterStart = range.lowerBound == query.startIndex
            || query[query.index(before: range.lowerBound)] == "&"
        guard isParameterStart else { return nil }
        let value = String(query[range.upperBound...])
        return value.isEmpty ? nil : percentDecoded(value)
    }

    /// Deliberately no `+`-as-space handling: neither parameter is form-encoded,
    /// and a `+` in a returning URL is a literal one.
    private static func percentDecoded(_ value: String) -> String {
        value.removingPercentEncoding ?? value
    }
}

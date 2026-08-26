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
    /// Whether Safari has Cadence's extension switched on. Surfaced in
    /// Settings, because a disabled extension means Safari blocks nothing and
    /// the app has no way to tell from the blocklist alone.
    private(set) var safariExtension: SafariExtensionStatus = .unknown

    private static let defaultsKey = "cadence.blockedSites"
    private static let disabledSitesKey = "cadence.disabledSites"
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
        // Check at the one moment the answer matters. A Safari extension the
        // user never switched on blocks nothing, and the blocklist in
        // Settings looks identical either way.
        refreshSafariExtensionState()
    }

    /// Mark blocking as inactive. The next poll clears each browser's rules.
    func deactivate() {
        isSessionActive = false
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

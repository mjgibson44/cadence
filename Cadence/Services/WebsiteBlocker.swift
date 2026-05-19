import Foundation
import Network
import Observation

/// Owns the user's website blocklist and exposes the current session state
/// over a tiny HTTP endpoint on 127.0.0.1. The Cadence Chrome extension polls
/// this endpoint and applies block rules locally — no /etc/hosts edits, no
/// admin prompts.
@Observable
final class WebsiteBlocker {
    /// Port the local control server binds to. Hard-coded so the Chrome
    /// extension can address it without configuration.
    static let port: UInt16 = 53117

    private(set) var blockedSites: [String] = []
    private(set) var isSessionActive: Bool = false
    private(set) var serverRunning: Bool = false
    /// Session typeIds that should trigger blocking when active.
    /// Defaults to Focus + meetings on a fresh install.
    private(set) var blockingTypeIds: Set<String> = []

    private static let defaultsKey = "cadence.blockedSites"
    private static let blockingTypesKey = "cadence.blockingTypeIds"
    private let server: LocalControlServer

    init() {
        blockedSites = UserDefaults.standard.stringArray(forKey: Self.defaultsKey) ?? []
        let needsDefaultBlockingTypes = UserDefaults.standard.object(forKey: Self.blockingTypesKey) == nil
        if needsDefaultBlockingTypes {
            blockingTypeIds = ["focus", "meeting"]
        } else {
            blockingTypeIds = Set(UserDefaults.standard.stringArray(forKey: Self.blockingTypesKey) ?? [])
        }
        server = LocalControlServer(port: Self.port)
        if needsDefaultBlockingTypes {
            UserDefaults.standard.set(Array(blockingTypeIds), forKey: Self.blockingTypesKey)
        }
        server.stateProvider = { [weak self] in
            guard let self else { return ControlState(active: false, sites: []) }
            return ControlState(active: self.isSessionActive, sites: self.blockedSites)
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

    /// Mark blocking as active. The next extension poll picks it up.
    func activate() {
        isSessionActive = true
    }

    /// Mark blocking as inactive. The next extension poll clears the rules.
    func deactivate() {
        isSessionActive = false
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

/// Minimal HTTP server: returns a JSON snapshot for any GET to `/state`.
/// Doesn't bother parsing the request — the extension is the only client.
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
        // Read up to 8KB, then ignore the request and respond with state.
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] _, _, _, _ in
            guard let self else { connection.cancel(); return }
            let body: Data
            do {
                body = try JSONEncoder().encode(self.stateProvider())
            } catch {
                body = Data("{\"active\":false,\"sites\":[]}".utf8)
            }
            let header = """
            HTTP/1.1 200 OK\r
            Content-Type: application/json\r
            Access-Control-Allow-Origin: *\r
            Cache-Control: no-store\r
            Content-Length: \(body.count)\r
            Connection: close\r
            \r

            """
            var response = Data(header.utf8)
            response.append(body)
            connection.send(content: response, completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
    }
}

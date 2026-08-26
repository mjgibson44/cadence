import Foundation
import SafariServices

/// Native half of the Safari web extension.
///
/// The JavaScript half does the blocking on its own — it polls Cadence's
/// control server directly and keeps its `declarativeNetRequest` rules in
/// step. This handler exists as the fallback for that poll: Safari applies
/// App Transport Security to the extension's own `fetch`, and if a future
/// release stops exempting loopback the JavaScript loses its only way to
/// read the session. A native message runs outside that restriction, so the
/// extension can ask us instead and carry on blocking.
///
/// Replaces the Apple Events sweep the Mac app used to run. That needed a
/// sandbox temporary exception to talk to Safari, blocked only top-level
/// tabs, and left a blocked page visible until the next two-second poll
/// caught it. Rules registered inside Safari cover subresources and frames
/// and stop the load before it starts.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {

    /// Same endpoint the Chrome extension polls, so both browsers read one
    /// source of truth from the running app.
    private static let stateURL = URL(string: "http://127.0.0.1:53117/state")!
    /// Well short of Safari's patience for a native message, and far longer
    /// than a loopback request needs.
    private static let timeout: TimeInterval = 5

    func beginRequest(with context: NSExtensionContext) {
        fetchState { payload in
            let response = NSExtensionItem()
            response.userInfo = [SFExtensionMessageKey: payload]
            context.completeRequest(returningItems: [response])
        }
    }

    /// Always answers. A failure resolves to "no session", because refusing
    /// to answer would leave the extension holding whichever rules it last
    /// installed — and a stale block outlives the session that justified it.
    private func fetchState(completion: @escaping ([String: Any]) -> Void) {
        var request = URLRequest(url: Self.stateURL)
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.timeoutInterval = Self.timeout

        URLSession.shared.dataTask(with: request) { data, _, _ in
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else {
                completion(["active": false, "sites": []])
                return
            }
            completion([
                "active": json["active"] as? Bool ?? false,
                "sites": json["sites"] as? [String] ?? [],
            ])
        }.resume()
    }
}

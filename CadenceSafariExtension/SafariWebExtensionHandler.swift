import Foundation
import SafariServices

/// Native half of the Safari web extension: it answers the extension's
/// question "is a session running, and what's on the list?".
///
/// The extension asks us rather than fetching the app's control endpoint
/// itself, and that indirection is the privacy design. A `fetch` from the
/// extension would need `http://127.0.0.1/*` in its host permissions, and
/// Safari presents any host permission as access to browsing data. Asking
/// the containing app costs no permission at all, so the extension ships
/// with none — it hands Safari a list of hostnames and can read nothing.
///
/// It also sidesteps App Transport Security, which applies to an extension's
/// own requests but not to ours.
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

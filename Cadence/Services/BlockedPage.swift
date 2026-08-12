import Foundation

/// The block screen Safari tabs get redirected to, served by
/// `LocalControlServer` at `/blocked`. Mirrors `chrome-extension/blocked.html`,
/// plus a small script that sends the tab back where it came from once the
/// session ends — the Safari path knows the original URL, so it can undo itself.
enum BlockedPage {
    static func html(site: String?, returnURL: String?) -> String {
        let heading = site.map { "\(escape($0)) is blocked." } ?? "This site is blocked."
        let returnLiteral = jsStringLiteral(returnURL)
        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
            <meta charset="utf-8">
            <title>Blocked — Cadence</title>
            <style>
                :root { color-scheme: dark; }
                html, body { margin: 0; height: 100%; }
                body {
                    font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", sans-serif;
                    background: radial-gradient(circle at top, #1f2937 0%, #0b1220 55%, #050810 100%);
                    color: #e6e8eb;
                    display: flex;
                    align-items: center;
                    justify-content: center;
                    min-height: 100%;
                    padding: 24px;
                    box-sizing: border-box;
                }
                .card { max-width: 460px; text-align: center; }
                .badge {
                    display: inline-flex;
                    align-items: center;
                    gap: 8px;
                    padding: 6px 12px;
                    border-radius: 999px;
                    background: rgba(96, 165, 250, 0.12);
                    color: #93c5fd;
                    font-size: 12px;
                    font-weight: 600;
                    letter-spacing: 0.04em;
                    text-transform: uppercase;
                    margin-bottom: 24px;
                }
                .badge .dot {
                    width: 8px;
                    height: 8px;
                    border-radius: 999px;
                    background: #60a5fa;
                    box-shadow: 0 0 0 4px rgba(96, 165, 250, 0.18);
                }
                h1 {
                    font-size: 36px;
                    font-weight: 600;
                    margin: 0 0 12px;
                    letter-spacing: -0.02em;
                    overflow-wrap: anywhere;
                }
                p {
                    font-size: 16px;
                    line-height: 1.55;
                    color: #9aa3af;
                    margin: 0 0 12px;
                }
                .footer { margin-top: 28px; font-size: 13px; color: #6b7280; }
            </style>
        </head>
        <body>
            <main class="card">
                <span class="badge"><span class="dot"></span>Cadence focus mode</span>
                <h1>\(heading)</h1>
                <p>You're in a focus session. This site will be available again as soon as the session ends.</p>
                <div class="footer">Close this tab and get back to it.</div>
            </main>
            <script>
                // Same origin as the control endpoint, so this is a plain fetch.
                const RETURN_URL = \(returnLiteral);
                async function checkSession() {
                    try {
                        const res = await fetch("/state", { cache: "no-store" });
                        if (!res.ok) return;
                        const state = await res.json();
                        if (!state.active && RETURN_URL) location.replace(RETURN_URL);
                    } catch (_e) {
                        // Cadence quit or the port moved — leave the page up.
                    }
                }
                setInterval(checkSession, 3000);
            </script>
        </body>
        </html>
        """
    }

    private static func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    /// Only http(s) targets are worth returning to, and anything else could be a
    /// `javascript:` URL smuggled in through the query string.
    private static func jsStringLiteral(_ raw: String?) -> String {
        guard let raw,
              let scheme = URL(string: raw)?.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return "null" }
        let escaped = raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "<", with: "\\u003c")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
        return "\"\(escaped)\""
    }
}

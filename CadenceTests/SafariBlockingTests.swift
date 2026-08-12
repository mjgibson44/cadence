import XCTest
@testable import Cadence

/// Covers the Safari blocking path: request routing for the blocked page, and
/// the escaping that keeps a hostile URL from reaching the page or the script.
final class SafariBlockingTests: XCTestCase {

    // MARK: - Request routing

    private func target(_ requestLine: String) -> (path: String, query: String) {
        LocalControlServer.requestTarget(from: Data("\(requestLine)\r\nHost: 127.0.0.1\r\n\r\n".utf8))
    }

    func testStateRequestRoutes() {
        XCTAssertEqual(target("GET /state HTTP/1.1").path, "/state")
    }

    func testBlockedRequestSplitsPathAndQuery() {
        let t = target("GET /blocked?site=twitter.com HTTP/1.1")
        XCTAssertEqual(t.path, "/blocked")
        XCTAssertEqual(t.query, "site=twitter.com")
    }

    func testMalformedRequestFallsBackToState() {
        XCTAssertEqual(LocalControlServer.requestTarget(from: nil).path, "/state")
        XCTAssertEqual(target("GARBAGE").path, "/state")
    }

    func testSiteParameterIsDecoded() {
        let t = target("GET /blocked?site=old.reddit.com&url=https://old.reddit.com/ HTTP/1.1")
        XCTAssertEqual(LocalControlServer.queryValue("site", in: t.query), "old.reddit.com")
    }

    /// The return URL is unencoded and last, so its own `&`s belong to it.
    func testReturnURLKeepsItsOwnQueryString() {
        let t = target("GET /blocked?site=twitter.com&url=https://twitter.com/a?b=1&c=2 HTTP/1.1")
        XCTAssertEqual(LocalControlServer.returnURL(in: t.query), "https://twitter.com/a?b=1&c=2")
    }

    func testReturnURLIsPercentDecodedButKeepsLiteralPlus() {
        XCTAssertEqual(LocalControlServer.returnURL(in: "url=https%3A%2F%2Fa.com%2Fx%20y"), "https://a.com/x y")
        XCTAssertEqual(LocalControlServer.returnURL(in: "url=https://a.com/?q=a+b"), "https://a.com/?q=a+b")
    }

    func testReturnURLAbsentOrNotAParameter() {
        XCTAssertNil(LocalControlServer.returnURL(in: "site=a.com"))
        XCTAssertNil(LocalControlServer.returnURL(in: "site=curl=x"))
    }

    // MARK: - Blocked page

    func testBlockedPageNamesTheSite() {
        XCTAssertTrue(BlockedPage.html(site: "reddit.com", returnURL: nil).contains("<h1>reddit.com is blocked.</h1>"))
    }

    func testBlockedPageEscapesSite() {
        let html = BlockedPage.html(site: "<script>evil()</script>", returnURL: nil)
        XCTAssertFalse(html.contains("<script>evil()</script>"))
        XCTAssertTrue(html.contains("&lt;script&gt;"))
    }

    func testBlockedPageEmbedsHTTPReturnURL() {
        let html = BlockedPage.html(site: "reddit.com", returnURL: "https://old.reddit.com/r/swift")
        XCTAssertTrue(html.contains("RETURN_URL = \"https://old.reddit.com/r/swift\""))
    }

    func testBlockedPageRejectsNonHTTPReturnURL() {
        for hostile in ["javascript:alert(1)", "data:text/html,x", "file:///etc/passwd"] {
            XCTAssertTrue(
                BlockedPage.html(site: "a.com", returnURL: hostile).contains("RETURN_URL = null"),
                "\(hostile) should not be used as a return target"
            )
        }
        XCTAssertTrue(BlockedPage.html(site: "a.com", returnURL: nil).contains("RETURN_URL = null"))
    }

    func testBlockedPageCannotBreakOutOfTheScriptTag() {
        let html = BlockedPage.html(site: "a.com", returnURL: "https://a.com/\"</script><script>evil()</script>")
        XCTAssertFalse(html.contains("</script><script>evil()"))
    }

    // MARK: - Generated AppleScript

    func testScriptQuotesEachDomain() {
        let source = SafariBlocker.source(domains: ["twitter.com", "reddit.com"], redirectBase: "http://127.0.0.1:53117/blocked")
        XCTAssertTrue(source.contains("set blockedDomains to {\"twitter.com\", \"reddit.com\"}"))
        XCTAssertTrue(source.contains("set redirectBase to \"http://127.0.0.1:53117/blocked\""))
    }

    func testScriptEscapesQuotesInDomains() {
        let source = SafariBlocker.source(domains: ["a\"b.com"], redirectBase: "http://x")
        XCTAssertTrue(source.contains("{\"a\\\"b.com\"}"))
    }

    // MARK: - Blocklist normalization feeding the matcher

    func testNormalizeStripsSchemePathAndWWW() {
        XCTAssertEqual(WebsiteBlocker.normalize("https://www.Twitter.com/home"), "twitter.com")
        XCTAssertEqual(WebsiteBlocker.normalize("  reddit.com  "), "reddit.com")
        XCTAssertNil(WebsiteBlocker.normalize("not a domain"))
    }
}

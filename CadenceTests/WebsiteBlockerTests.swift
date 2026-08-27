import XCTest
@testable import Cadence

/// Covers the blocklist normalization that decides what both browser
/// extensions are told to block.
final class WebsiteBlockerTests: XCTestCase {

    // MARK: - Blocklist normalization feeding the matcher

    func testNormalizeStripsSchemePathAndWWW() {
        XCTAssertEqual(WebsiteBlocker.normalize("https://www.Twitter.com/home"), "twitter.com")
        XCTAssertEqual(WebsiteBlocker.normalize("  reddit.com  "), "reddit.com")
        XCTAssertNil(WebsiteBlocker.normalize("not a domain"))
    }
}

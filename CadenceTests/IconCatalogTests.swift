import AppKit
import XCTest
@testable import Cadence

/// The icon set, and the pipeline that builds it. These are the tests that
/// notice when `tools/icons.py` has been edited but not re-run, or when an
/// icon was added to the manifest and the asset catalog never regenerated.
final class IconCatalogTests: XCTestCase {

    func testEveryCatalogEntryHasAnAssetThatActuallyLoads() {
        // Not just "the imageset exists": a normalised SVG the asset compiler
        // choked on still leaves the imageset there, and returns nil here.
        for entry in IconCatalog.all {
            XCTAssertNotNil(NSImage(named: entry.asset),
                            "\(entry.asset) is in the catalog but didn't load from the bundle")
        }
    }

    func testCatalogHasNoDuplicatesAndEveryEntryIsInAKnownGroup() {
        XCTAssertEqual(IconCatalog.assetNames.count, IconCatalog.all.count)
        for entry in IconCatalog.all {
            XCTAssertTrue(IconCatalog.groups.contains(entry.group),
                          "\(entry.asset) sits in unknown group \(entry.group)")
        }
        XCTAssertEqual(IconCatalog.all.count,
                       IconCatalog.groups.reduce(0) { $0 + IconCatalog.entries(in: $1).count })
    }

    /// Types and habits saved before the catalog existed store SF Symbol
    /// names. Every one of them has to keep resolving, or an upgrade silently
    /// swaps somebody's icons for fallback symbols.
    func testLegacySymbolNamesStillResolveToCatalogAssets() {
        for (symbol, asset) in Theme.symbolAssets {
            XCTAssertEqual(TypeIcon.asset(for: symbol), asset)
            XCTAssertTrue(IconCatalog.assetNames.contains(asset),
                          "\(symbol) maps to \(asset), which is no longer in the catalog")
        }
    }

    func testShippedDefaultsAllDrawFromTheCatalog() {
        for type in SessionTypeConfig.defaultTypes {
            XCTAssertNotNil(TypeIcon.asset(for: type.icon),
                            "default type \(type.name) has no icon asset")
        }
        for starter in HabitStore.starterHabits {
            XCTAssertNotNil(TypeIcon.asset(for: starter.icon),
                            "starter habit \(starter.name) has no icon asset")
        }
    }

    /// An asset name picked from the catalog is stored as-is, so it has to
    /// resolve without going through the legacy map.
    func testCatalogAssetNamesResolveToThemselves() {
        XCTAssertEqual(TypeIcon.asset(for: "IconDumbbell"), "IconDumbbell")
        XCTAssertNil(TypeIcon.asset(for: "chevron.left"),
                     "an SF Symbol with no asset behind it should fall through to the symbol")
    }

    func testSearchMatchesKeywordsRatherThanOnlyAssetNames() {
        let gym = IconCatalog.search("gym").map(\.asset)
        XCTAssertTrue(gym.contains("IconDumbbell"), "got \(gym)")
        XCTAssertTrue(IconCatalog.search("MEDITATE").map(\.asset).contains("IconBrain"))
        XCTAssertTrue(IconCatalog.search("").isEmpty, "an empty query is the grouped view, not a match-all")
        XCTAssertTrue(IconCatalog.search("   ").isEmpty)
        XCTAssertTrue(IconCatalog.search("zzzzz").isEmpty)
    }
}

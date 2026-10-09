import XCTest
@testable import Cadence

final class BreathingTests: XCTestCase {
    /// 4-7-8: dark at the start, full by four seconds, still full at
    /// eleven, and back to dark at nineteen — easing through the middle of
    /// each move rather than stepping.
    func testTheBreathIsFourSevenEight() {
        let breath = Breath.fourSevenEight
        XCTAssertEqual(breath.period, 19)
        func level(at seconds: Double) -> Double { breath.level(atPhase: seconds / breath.period) }
        XCTAssertEqual(level(at: 0), 0, accuracy: 0.0001)
        XCTAssertEqual(level(at: 2), 0.5, accuracy: 0.0001)
        XCTAssertEqual(level(at: 4), 1, accuracy: 0.0001)
        XCTAssertEqual(level(at: 7.5), 1, accuracy: 0.0001)
        XCTAssertEqual(level(at: 10.99), 1, accuracy: 0.0001)
        XCTAssertEqual(level(at: 15), 0.5, accuracy: 0.0001)
        XCTAssertEqual(level(at: 18.999), 0, accuracy: 0.0001)
    }

    /// Any phase lands in the pass, and a hold too long for it is cut short.
    func testTheBreathWraps() {
        let breath = Breath.fourSevenEight
        XCTAssertEqual(breath.level(atPhase: 1.1), breath.level(atPhase: 0.1), accuracy: 0.0001)
        XCTAssertEqual(breath.level(atPhase: -0.9), breath.level(atPhase: 0.1), accuracy: 0.0001)
        let short = Breath(period: 8, rise: 4, hold: 0)
        XCTAssertEqual(short.level(atPhase: 0.5), 1, accuracy: 0.0001)
        XCTAssertEqual(short.level(atPhase: 0.75), 0.5, accuracy: 0.0001)
        XCTAssertEqual(Breath(period: 6).level(atPhase: 0.99), 1, accuracy: 0.0001)
    }

    /// At full size the light is the reference image, cell for cell, less
    /// its unlit cells: cream at the centre, amber on the arms, a plus rather
    /// than a disc, and black by the corners.
    func testTheLightMatchesTheReference() {
        XCTAssertEqual(BreathingField.intensity(across: 0, down: 0), 1, accuracy: 0.0001)
        XCTAssertEqual(BreathingField.intensity(across: 1, down: 0), 202 / 242, accuracy: 0.0001)
        XCTAssertEqual(BreathingField.intensity(across: 0, down: -2), 124 / 242, accuracy: 0.0001)
        XCTAssertGreaterThan(BreathingField.intensity(across: 2, down: 0),
                             BreathingField.intensity(across: 1, down: 1))
        XCTAssertEqual(BreathingField.intensity(across: 6, down: 6), 0)
        XCTAssertLessThan(BreathingField.intensity(across: 9, down: 0), 0.005)
        let centre = BreathingField.rgb(1)
        XCTAssertEqual(centre.red, 1, accuracy: 0.001)
        XCTAssertEqual(centre.green, 227 / 255, accuracy: 0.001)
        let dark = BreathingField.rgb(0)
        XCTAssertEqual(dark.red + dark.green + dark.blue, 0, accuracy: 0.0001)
    }

    /// Nothing at the bottom of a breath, so it grows out of the dark; the
    /// centre lights before the rest spreads; past the reference at the top.
    func testTheLightGrowsOutOfTheDark() {
        XCTAssertEqual(BreathingField.light(level: 0).gain, 0)
        XCTAssertLessThan(BreathingField.light(level: 0.05).scale, 0.2)
        XCTAssertEqual(BreathingField.light(level: 0.5).gain, 1)
        XCTAssertGreaterThan(BreathingField.light(level: 1).scale, 1)
    }

    /// The cells shimmer only near the top of a breath, each in its own
    /// time, and the same cell at the same moment always looks the same.
    func testTheLightSparklesOnlyAtTheTop() {
        XCTAssertEqual(BreathingField.sparkle(level: 0.5), 0)
        XCTAssertEqual(BreathingField.sparkle(level: 0.8), 0)
        XCTAssertGreaterThan(BreathingField.sparkle(level: 1), 0.2)
        XCTAssertEqual(BreathingField.twinkle(column: 2, row: -1, at: 100),
                       BreathingField.twinkle(column: 2, row: -1, at: 100))
        XCTAssertNotEqual(BreathingField.twinkle(column: 2, row: -1, at: 100),
                          BreathingField.twinkle(column: -1, row: 2, at: 100))
        for second in stride(from: 0.0, to: 30, by: 0.37) {
            let value = BreathingField.twinkle(column: 3, row: 4, at: second)
            XCTAssert((-0.7...1.3).contains(value))
        }
    }

    /// The core of the light holds steady while it shimmers: the centre
    /// cell not at all, the shimmer growing with the distance out.
    func testTheCoreStaysSolid() {
        XCTAssertEqual(BreathingField.sparkleSpread(across: 0, down: 0), 0)
        XCTAssertEqual(BreathingField.sparkleSpread(across: 0.5, down: 0), 0)
        let near = BreathingField.sparkleSpread(across: 1.2, down: 0)
        let far = BreathingField.sparkleSpread(across: 2, down: 0)
        XCTAssertGreaterThan(near, 0)
        XCTAssertGreaterThan(far, near)
        XCTAssertEqual(BreathingField.sparkleSpread(across: 4, down: 3), 1)
    }

    /// Music switched off before the loop existed stays off; music that was
    /// on becomes the loop, which is what a break sounds like now.
    func testTheOldMusicSwitchCarriesOver() throws {
        let decoder = JSONDecoder()
        let quiet = try decoder.decode(PreferencesStore.Stored.self, from: Data(#"{"breakPlaysMusic":false}"#.utf8))
        XCTAssertEqual(quiet.breakSound, .silence)
        let playing = try decoder.decode(PreferencesStore.Stored.self, from: Data(#"{"breakPlaysMusic":true}"#.utf8))
        XCTAssertEqual(playing.breakSound, .breathing)
        let chosen = try decoder.decode(PreferencesStore.Stored.self,
                                        from: Data(#"{"breakPlaysMusic":false,"breakSound":"playlist"}"#.utf8))
        XCTAssertEqual(chosen.breakSound, .playlist)
    }
}

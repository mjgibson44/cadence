import XCTest
@testable import Cadence

final class BreathingTests: XCTestCase {
    /// Quiet, then loud, then quiet: the light is dark, then bright, then
    /// dark — stretched to fill 0...1 — and the pass is the clip's length.
    func testTheBreathFollowsTheClipsLoudness() {
        let rate = 1000.0
        let samples: [Float] = (0..<4000).map { index in
            let loud = index >= 1000 && index < 3000
            return (loud ? 0.5 : 0.001) * (index % 2 == 0 ? 1 : -1)
        }
        let breath = Breath.measuring(samples: samples, sampleRate: rate)
        XCTAssertEqual(breath.period, 4, accuracy: 0.001)
        XCTAssertEqual(breath.levels.min() ?? -1, 0, accuracy: 0.0001)
        XCTAssertEqual(breath.levels.max() ?? -1, 1, accuracy: 0.0001)
        XCTAssertLessThan(breath.level(atPhase: 0.05), 0.2)
        XCTAssertGreaterThan(breath.level(atPhase: 0.5), 0.9)
        XCTAssertLessThan(breath.level(atPhase: 0.95), 0.2)
    }

    /// The end of a pass runs into its start, and any phase lands in it.
    func testTheBreathWraps() {
        let breath = Breath(period: 4, levels: [0, 1, 0, 0.5], step: 1)
        XCTAssertEqual(breath.level(atPhase: 0.125), 0.5, accuracy: 0.0001)
        XCTAssertEqual(breath.level(atPhase: 0.875), 0.25, accuracy: 0.0001)
        XCTAssertEqual(breath.level(atPhase: 1.125), breath.level(atPhase: 0.125), accuracy: 0.0001)
        XCTAssertEqual(breath.level(atPhase: -0.875), breath.level(atPhase: 0.125), accuracy: 0.0001)
    }

    /// A silent clip has nothing to breathe with, so it breathes evenly.
    func testASilentClipBreathesEvenly() {
        let breath = Breath.measuring(samples: Array(repeating: 0, count: 8000), sampleRate: 1000)
        XCTAssertEqual(breath.period, 8, accuracy: 0.001)
        XCTAssertGreaterThan(breath.level(atPhase: 0.5), 0.99)
    }

    /// At full size the light is the reference image, cell for cell: cream
    /// at the centre, amber on the arms, and a plus rather than a disc.
    func testTheLightMatchesTheReference() {
        XCTAssertEqual(BreathingField.intensity(across: 0, down: 0), 1, accuracy: 0.0001)
        XCTAssertEqual(BreathingField.intensity(across: 1, down: 0), 215 / 255, accuracy: 0.0001)
        XCTAssertEqual(BreathingField.intensity(across: 0, down: -2), 137 / 255, accuracy: 0.0001)
        XCTAssertGreaterThan(BreathingField.intensity(across: 2, down: 0),
                             BreathingField.intensity(across: 1, down: 1))
        XCTAssertLessThan(BreathingField.intensity(across: 20, down: 0), 0.005)
        let centre = BreathingField.rgb(1)
        XCTAssertEqual(centre.red, 1, accuracy: 0.001)
        XCTAssertEqual(centre.green, 227 / 255, accuracy: 0.001)
        let dark = BreathingField.rgb(0)
        XCTAssertEqual(dark.red + dark.green + dark.blue, 0, accuracy: 0.0001)
    }

    /// Fade goes to dark at the bottom of a breath; grow keeps an ember and
    /// spreads past the reference at the top.
    func testEachStyleAtEachEndOfABreath() {
        XCTAssertEqual(BreathingField.light(level: 0, style: .fade).gain, 0)
        XCTAssertEqual(BreathingField.light(level: 1, style: .fade).scale, 1)
        XCTAssertGreaterThan(BreathingField.light(level: 0, style: .grow).gain, 0.4)
        XCTAssertLessThan(BreathingField.light(level: 0, style: .grow).scale, 0.5)
        XCTAssertGreaterThan(BreathingField.light(level: 1, style: .grow).scale, 1)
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
        XCTAssertEqual(PreferencesStore(persisted: false).breathingStyle, .grow)
    }
}

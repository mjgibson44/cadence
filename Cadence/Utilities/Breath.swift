import Foundation

/// One breath of the break's light, 4-7-8: it grows for `rise` seconds,
/// holds at its fullest for `hold`, then shrinks back to nothing over
/// whatever's left of the pass — eight seconds of a 19-second loop. The pass
/// is the loop's length, so the light starts again each time the clip does.
struct Breath: Equatable {
    /// One pass, in seconds: the loop's length.
    let period: TimeInterval
    /// Seconds from dark to full: breathing in.
    var rise: TimeInterval = 4
    /// Seconds held at full before it starts back down.
    var hold: TimeInterval = 7

    /// In for four, hold for seven, out for eight.
    static let fourSevenEight = Breath(period: 19)

    /// Brightness, 0...1, at `phase` (0..<1 through the pass). Each move
    /// eases in and out, so the light never lurches at a turn; the end of
    /// the pass, back at dark, runs into its start.
    func level(atPhase phase: Double) -> Double {
        guard period > 0 else { return 0 }
        let time = (phase - phase.rounded(.down)) * period
        let rise = min(max(0, self.rise), period)
        let hold = min(max(0, self.hold), period - rise)
        let fall = period - rise - hold
        if time < rise { return Self.eased(time / rise) }
        if time < rise + hold || fall <= 0 { return 1 }
        return 1 - Self.eased((time - rise - hold) / fall)
    }

    /// For when there's no clip to keep time with.
    static let fallback = fourSevenEight

    private static func eased(_ progress: Double) -> Double {
        0.5 - 0.5 * cos(.pi * min(1, max(0, progress)))
    }
}

/// The light itself: a plus of warm cells at the centre of the grid, fading
/// out across it. Measured cell by cell off the reference image, one
/// quadrant's worth since it's the same both ways in both directions, and
/// read between the cells so it can be drawn larger or smaller than it was.
enum BreathingField {
    /// Brightness (the red channel, of 255) by distance from the centre cell,
    /// `[down][across]` — less the reference's own unlit cells, `floor`, so
    /// the light fades to black rather than to a grid.
    private static let table: [[Double]] = [
        [255, 215, 137, 52, 26, 22, 19],
        [215, 83, 81, 32, 23, 20, 16],
        [137, 81, 34, 27, 20, 18, 14],
        [52, 32, 27, 23, 18, 16, 14],
        [26, 23, 20, 18, 16, 14, 14],
        [22, 20, 18, 16, 14, 14, 13],
        [19, 16, 14, 14, 14, 13, 13],
    ].map { $0.map { max(0, $0 - floor) / (255 - floor) } }

    /// The reference image's cells where no light reaches them.
    private static let floor = 13.0

    /// How far out, in cells, the measurements go.
    static let measuredReach = Double(table.count - 1)
    /// How far out, in cells, past `measuredReach`, the glow takes to fall
    /// by a factor of e.
    private static let falloff = 1.5

    /// Brightness, 0...1, at an offset from the centre in cells.
    static func intensity(across x: Double, down y: Double) -> Double {
        let edge = measuredReach
        let u = min(abs(x), edge), v = min(abs(y), edge)
        let i0 = Int(u), j0 = Int(v)
        let i1 = min(i0 + 1, table.count - 1), j1 = min(j0 + 1, table.count - 1)
        let fu = u - Double(i0), fv = v - Double(j0)
        let top = table[j0][i0] + (table[j0][i1] - table[j0][i0]) * fu
        let bottom = table[j1][i0] + (table[j1][i1] - table[j1][i0]) * fu
        let inside = top + (bottom - top) * fv
        let beyond = max(0, abs(x) - edge) + max(0, abs(y) - edge)
        return inside * exp(-beyond / falloff)
    }

    /// How far out the light reaches before it's too faint to see, in cells
    /// at full size.
    static let reach = measuredReach + falloff

    /// The colour a cell glows at `intensity`: black, through brown and
    /// amber, to cream at the very centre — each step sampled from the same
    /// image.
    static func rgb(_ intensity: Double) -> (red: Double, green: Double, blue: Double) {
        let t = min(1, max(0, intensity))
        var lower = ramp[0]
        for stop in ramp.dropFirst() {
            if t <= stop.at {
                let fraction = (t - lower.at) / (stop.at - lower.at)
                return ((lower.red + (stop.red - lower.red) * fraction) / 255,
                        (lower.green + (stop.green - lower.green) * fraction) / 255,
                        (lower.blue + (stop.blue - lower.blue) * fraction) / 255)
            }
            lower = stop
        }
        return (lower.red / 255, lower.green / 255, lower.blue / 255)
    }

    private static let ramp: [(at: Double, red: Double, green: Double, blue: Double)] = [
        (0, 0, 0, 0),
        (14 / 255, 14, 11, 0),
        (34 / 255, 34, 25, 5),
        (52 / 255, 52, 33, 8),
        (83 / 255, 83, 57, 9),
        (137 / 255, 137, 93, 12),
        (215 / 255, 215, 151, 29),
        (1, 255, 227, 175),
    ]

    /// How much the cells shimmer at `level` of a breath: none on the way
    /// up, coming in near the top, and fully through the hold, so the light
    /// stays alive while it waits rather than sitting still.
    static func sparkle(level: Double) -> Double {
        let t = min(1, max(0, (level - 0.8) / 0.2))
        return 0.3 * t * t * (3 - 2 * t)
    }

    /// How much of the shimmer a cell takes by how far it is from the
    /// centre, in the light's own cells, 0...1: none at the core, which
    /// holds steady and solid, coming in over the next couple of cells and
    /// all of it from there out.
    static func sparkleSpread(across x: Double, down y: Double) -> Double {
        let t = min(1, max(0, (hypot(x, y) - 0.6) / 1.9))
        return t * t * (3 - 2 * t)
    }

    /// One cell's shimmer at `seconds`, within -0.65...1.3: a slow swell of
    /// its own, and now and then a brief glint. Each cell keeps its own pace
    /// and timing, so the light moves without pulsing as one.
    static func twinkle(column: Int, row: Int, at seconds: Double) -> Double {
        let swell = sin(2 * .pi * (0.3 + 0.5 * cellNoise(column, row, 1)) * seconds
                        + 2 * .pi * cellNoise(column, row, 2))
        let glint = sin(2 * .pi * (0.15 + 0.25 * cellNoise(column, row, 3)) * seconds
                        + 2 * .pi * cellNoise(column, row, 4))
        return 0.6 * swell + 0.75 * pow(max(0, glint), 12) - 0.05
    }

    /// A steady 0..<1 for each cell and `salt`, the same every frame.
    private static func cellNoise(_ column: Int, _ row: Int, _ salt: UInt64) -> Double {
        var h = UInt64(bitPattern: Int64(column)) &* 0x9E37_79B9_7F4A_7C15
            ^ UInt64(bitPattern: Int64(row)) &* 0xC2B2_AE3D_27D4_EB4F
            ^ salt &* 0x1656_67B1_9E37_79F9
        h ^= h >> 33
        h &*= 0xFF51_AFD7_ED55_8CCD
        h ^= h >> 33
        return Double(h >> 11) / Double(1 << 53)
    }

    /// How large and how bright the light is at `level` of a breath. At the
    /// bottom there's nothing: the centre cell rises out of the black first,
    /// and the rest spreads out from it as the breath comes in, past the
    /// reference at the top.
    static func light(level: Double) -> (scale: Double, gain: Double) {
        let level = min(1, max(0, level))
        let gain = min(1, level / 0.35)
        return (0.05 + 1.45 * level, gain * gain * (3 - 2 * gain))
    }
}

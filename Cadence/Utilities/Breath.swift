import Foundation

/// One breath of the break's light: how bright it is through one pass of the
/// loop, read off how loud the clip is at each moment. The clip swells in
/// over a second, holds, and fades out to nothing before it starts again, so
/// the light does the same — and since the curve is measured rather than
/// written down, a different clip brings its own breath with it.
struct Breath: Equatable {
    /// One pass, in seconds: the clip's length.
    let period: TimeInterval
    /// Brightness, 0...1, one value per `step` from the start of the pass.
    let levels: [Double]
    /// The time between two `levels`.
    let step: TimeInterval

    /// Brightness at `phase` (0..<1 through the pass), between the measured
    /// points rather than stepping from one to the next. The end of the pass
    /// runs into its start, the way the loop does.
    func level(atPhase phase: Double) -> Double {
        guard !levels.isEmpty, period > 0 else { return 0 }
        let wrapped = phase - phase.rounded(.down)
        let position = wrapped * period / step
        let index = min(Int(position), levels.count - 1)
        let fraction = min(1, position - Double(index))
        let next = levels[(index + 1) % levels.count]
        return levels[index] + (next - levels[index]) * fraction
    }

    /// An even rise and fall — for when there's no clip to measure.
    static func steady(period: TimeInterval) -> Breath {
        let count = 100
        return Breath(period: period,
                      levels: (0..<count).map { 0.5 - 0.5 * cos(2 * .pi * Double($0) / Double(count)) },
                      step: period / Double(count))
    }

    static let fallback = steady(period: 16)

    /// The breath in a clip's samples (mono, -1...1).
    ///
    /// Loudness is taken every `window` as decibels, since that's closer to
    /// how loud something sounds than the raw level is, and the bottom
    /// `range` dB below the peak is spread over 0...1. Smoothed so the light
    /// follows the swell of the clip rather than every beat in it — around
    /// the loop's join too, so the end eases into the start — then stretched
    /// so the quietest moment is dark and the loudest fully bright.
    static func measuring(samples: [Float], sampleRate: Double,
                          window: TimeInterval = 0.05,
                          range: Double = 36,
                          smoothing: TimeInterval = 0.4) -> Breath {
        let size = max(1, Int(sampleRate * window))
        guard sampleRate > 0, samples.count >= size * 4 else { return fallback }
        let period = Double(samples.count) / sampleRate

        let decibels: [Double] = stride(from: 0, to: samples.count, by: size).map { start in
            let end = min(start + size, samples.count)
            var sum: Double = 0
            for index in start..<end { sum += Double(samples[index]) * Double(samples[index]) }
            // Mean square in decibels is the RMS level's, without the root.
            return 10 * log10(sum / Double(end - start) + 1e-18)
        }
        let peak = decibels.max() ?? 0
        var levels = decibels.map { min(1, max(0, ($0 - (peak - range)) / range)) }
        let reach = max(1, Int(smoothing / window))
        levels = smoothed(smoothed(levels, reach: reach), reach: reach)

        guard let low = levels.min(), let high = levels.max(), high - low > 0.01 else {
            // One level all the way through: nothing to breathe with.
            return steady(period: period)
        }
        return Breath(period: period, levels: levels.map { ($0 - low) / (high - low) }, step: window)
    }

    /// A moving average `reach` either side, wrapping at the ends.
    private static func smoothed(_ values: [Double], reach: Int) -> [Double] {
        let count = values.count
        return (0..<count).map { index in
            var sum: Double = 0
            for offset in -reach...reach {
                sum += values[((index + offset) % count + count) % count]
            }
            return sum / Double(2 * reach + 1)
        }
    }
}

/// How the light shows a breath.
enum BreathingStyle: String, Codable, CaseIterable {
    /// The light spreads out from an ember at the centre as the breath comes
    /// in, and draws back into it as it goes out.
    case grow
    /// One size throughout, rising out of the dark and sinking back into it.
    case fade

    var label: String {
        switch self {
        case .grow: "Grow and shrink"
        case .fade: "Fade in and out"
        }
    }
}

/// The light itself: a plus of warm cells at the centre of the grid, fading
/// out across it. Measured cell by cell off the reference image, one
/// quadrant's worth since it's the same both ways in both directions, and
/// read between the cells so it can be drawn larger or smaller than it was.
enum BreathingField {
    /// Brightness (the red channel, of 255) by distance from the centre cell,
    /// `[down][across]`.
    private static let table: [[Double]] = [
        [255, 215, 137, 52, 26, 22, 19],
        [215, 83, 81, 32, 23, 20, 16],
        [137, 81, 34, 27, 20, 18, 14],
        [52, 32, 27, 23, 18, 16, 14],
        [26, 23, 20, 18, 16, 14, 14],
        [22, 20, 18, 16, 14, 14, 13],
        [19, 16, 14, 14, 14, 13, 13],
    ].map { $0.map { $0 / 255 } }

    /// How far out, in cells, the measurements go.
    static let measuredReach = Double(table.count - 1)
    /// How far out, in cells, past `measuredReach`, the glow takes to fall
    /// by a factor of e.
    private static let falloff = 4.0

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
    static let reach = measuredReach + 2 * falloff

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

    /// How large and how bright the light is at `level` of a breath. Grow
    /// keeps an ember lit at the bottom of the breath, so there's somewhere
    /// for it to grow from; fade goes all the way to dark.
    static func light(level: Double, style: BreathingStyle) -> (scale: Double, gain: Double) {
        let level = min(1, max(0, level))
        switch style {
        case .grow: return (0.25 + 1.0 * level, 0.55 + 0.45 * level)
        case .fade: return (1, level)
        }
    }
}

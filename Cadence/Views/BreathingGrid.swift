import SwiftUI

/// The break's light: cells glowing out of a black screen with a breath.
///
/// Nothing is drawn but the cells the light reaches — no grid around them —
/// so the light seems to grow out of the dark itself. Every frame redraws
/// only those cells, a few hundred at most, filled a colour at a time rather
/// than one by one.
struct BreathingGrid: View {
    /// Centre to centre, in points. The break fills a screen at the full
    /// size; the splash draws the same light a few cells across.
    var pitch: CGFloat = BreathingGrid.screenPitch
    /// How far through its breath the light is at a moment, 0...1.
    var level: (Date) -> Double

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            Canvas { context, size in
                Self.drawLight(in: &context, size: size, pitch: pitch,
                               level: level(timeline.date), time: timeline.date)
            }
        }
        .background(Color.black)
    }

    // MARK: - Drawing

    /// The break's cells, centre to centre, in points.
    static let screenPitch: CGFloat = 34

    /// The break's cell size for a screen of `size`: the full size where the
    /// light fits, smaller on a phone, so the light at its fullest still
    /// fades out before the screen's narrow edges.
    static func pitch(fitting size: CGSize) -> CGFloat {
        min(screenPitch, min(size.width, size.height) / 24)
    }

    /// The square for the cell `column` across and `row` down from the one
    /// at the centre of `size`.
    private static func cell(column: Int, row: Int, in size: CGSize, pitch: CGFloat) -> CGRect {
        let cellSize = pitch * 0.76
        return CGRect(x: size.width / 2 + CGFloat(column) * pitch - cellSize / 2,
                      y: size.height / 2 + CGFloat(row) * pitch - cellSize / 2,
                      width: cellSize, height: cellSize)
    }

    private static func corner(pitch: CGFloat) -> CGSize {
        CGSize(width: pitch * 0.12, height: pitch * 0.12)
    }

    /// Colours a cell can be, so cells the same brightness share one fill.
    private static let shades = 96

    private static func drawLight(in context: inout GraphicsContext, size: CGSize, pitch: CGFloat,
                                  level: Double, time: Date) {
        let light = BreathingField.light(level: level)
        let sparkle = BreathingField.sparkle(level: level)
        let seconds = time.timeIntervalSinceReferenceDate
        guard light.gain > 0.005 else { return }
        let reach = Int((BreathingField.reach * light.scale).rounded(.up))
        var byShade: [Int: Path] = [:]
        for row in -reach...reach {
            for column in -reach...reach {
                let across = Double(column) / light.scale, down = Double(row) / light.scale
                var intensity = light.gain * BreathingField.intensity(across: across, down: down)
                let spread = sparkle * BreathingField.sparkleSpread(across: across, down: down)
                if spread > 0 {
                    intensity *= 1 + spread * BreathingField.twinkle(column: column, row: row, at: seconds)
                }
                let shade = Int((intensity * Double(shades)).rounded())
                guard shade > 0 else { continue }
                byShade[shade, default: Path()].addRoundedRect(
                    in: cell(column: column, row: row, in: size, pitch: pitch),
                    cornerSize: corner(pitch: pitch))
            }
        }
        for (shade, path) in byShade {
            let rgb = BreathingField.rgb(Double(shade) / Double(shades))
            context.fill(path, with: .color(Color(red: rgb.red, green: rgb.green, blue: rgb.blue)))
        }
    }
}

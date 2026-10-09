import SwiftUI

/// The break's light: a grid of dark cells across the whole screen, the
/// centre ones glowing with a breath.
///
/// Two layers, so a frame only redraws what moves. The grid underneath is
/// drawn once per size: black cells over lines that are lightest at the
/// centre and sink into the dark at the edges. The light on top redraws
/// every frame, but only the cells near enough the centre to show any — a
/// few hundred, filled a colour at a time rather than one by one.
struct BreathingGrid: View {
    var style: BreathingStyle
    /// Centre to centre, in points. The break fills a screen at the full
    /// size; the splash draws the same light a few cells across.
    var pitch: CGFloat = BreathingGrid.screenPitch
    /// How far through its breath the light is at a moment, 0...1.
    var level: (Date) -> Double

    var body: some View {
        ZStack {
            Canvas { context, size in
                Self.drawGrid(in: &context, size: size, pitch: pitch)
            }
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                Canvas { context, size in
                    Self.drawLight(in: &context, size: size, pitch: pitch,
                                   level: level(timeline.date), style: style)
                }
            }
        }
        .background(Color.black)
    }

    // MARK: - Drawing

    /// What the lines between the cells sink to at the edges — and what a
    /// page around a small grid is filled with, so the two meet unseen.
    static let edgeColor = Color(red: 3 / 255, green: 3 / 255, blue: 3 / 255)

    /// The break's cells, centre to centre, in points.
    static let screenPitch: CGFloat = 34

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

    private static func drawGrid(in context: inout GraphicsContext, size: CGSize, pitch: CGFloat) {
        let bounds = CGRect(origin: .zero, size: size)
        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        context.fill(Path(bounds), with: .radialGradient(
            Gradient(colors: [Color(red: 18 / 255, green: 15 / 255, blue: 14 / 255),
                              Color(red: 9 / 255, green: 8 / 255, blue: 7 / 255),
                              edgeColor]),
            center: centre, startRadius: 0, endRadius: max(size.width, size.height) * 0.7))

        let columns = Int((size.width / 2 / pitch).rounded(.up)) + 1
        let rows = Int((size.height / 2 / pitch).rounded(.up)) + 1
        var cells = Path()
        for row in -rows...rows {
            for column in -columns...columns {
                cells.addRoundedRect(in: cell(column: column, row: row, in: size, pitch: pitch),
                                     cornerSize: corner(pitch: pitch))
            }
        }
        context.fill(cells, with: .color(.black))
    }

    /// Colours a cell can be, so cells the same brightness share one fill.
    private static let shades = 96

    private static func drawLight(in context: inout GraphicsContext, size: CGSize, pitch: CGFloat,
                                  level: Double, style: BreathingStyle) {
        let light = BreathingField.light(level: level, style: style)
        guard light.gain > 0.005 else { return }
        let reach = Int((BreathingField.reach * light.scale).rounded(.up))
        var byShade: [Int: Path] = [:]
        for row in -reach...reach {
            for column in -reach...reach {
                let intensity = light.gain * BreathingField.intensity(across: Double(column) / light.scale,
                                                                      down: Double(row) / light.scale)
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

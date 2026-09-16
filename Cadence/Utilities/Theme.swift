import SwiftUI

extension Color {
    /// Color from a 0xRRGGBB literal.
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

extension View {
    /// Header/title text that shrinks to fit a narrow window rather than
    /// wrapping or truncating.
    func scalableTitle(minScale: CGFloat = 0.6) -> some View {
        lineLimit(1).minimumScaleFactor(minScale)
    }
}

/// The dark grid-based design language shared by all four modes.
enum Theme {
    /// One corner radius for every rounded element in the app — grid cells,
    /// bars, chips, checkboxes, tiles and inline panels. Single knob so the
    /// whole app's roundness can be re-tuned in one place.
    static let radius: CGFloat = 2

    // Surfaces
    static let background = Color(hex: 0x141414)
    static let surface = Color(hex: 0x1A1A1A)
    static let chip = Color(hex: 0x2E2E2E)
    static let chipPressed = Color(hex: 0x3A3A3A)
    static let cellEmpty = Color(hex: 0x262626)
    /// Empty cell in the column the pointer is hovering over.
    static let cellHover = Color(hex: 0x3D3D3D)
    /// Placeholder fill for an upcoming calendar event on the Day grid — a
    /// step lighter than an empty cell, well short of any session colour.
    static let cellCalendar = Color(hex: 0x3A3A3A)
    static let divider = Color.white.opacity(0.10)
    static let cancelButton = Color(hex: 0x3A3A3A)

    // Text
    static let textPrimary = Color.white
    static let textSecondary = Color(hex: 0x8C8C8C)
    /// A step quieter again. For labels that ride alongside a brighter one and
    /// shouldn't compete with it — the mood and feeling words next to a
    /// session's type name.
    static let textTertiary = Color(hex: 0x6A6A6A)
    /// Text/icons drawn on top of a filled accent or type color.
    static let onFill = Color.black.opacity(0.85)

    // Accent (buttons, selection, habit fills)
    static let accent = Color(hex: 0xD9A03C)
    /// Behind the words a search matched: the accent, thinned so the text
    /// on it still reads.
    static let highlight = accent.opacity(0.4)

    // Entry kinds without a session type behind them: meals and mood entries
    // carry their own colors, matching their icons.
    static let food = Color(hex: 0x67CC2D)
    static let mood = Color(hex: 0xB75D1D)

    // Summary status bands: on target / off target / well off target.
    static let statusGood = Color(hex: 0x3DC24B)
    static let statusWarn = Color(hex: 0xD0982F)
    static let statusBad = Color(hex: 0xDB4747)

    // Session type palette (matches the block-colour reference), extended
    // with six more mixed to the same recipe — mid-bright, slightly muted —
    // so every NamedColor renders as part of one family instead of the six
    // extras falling back to the system colors.
    static let typeBlue = Color(hex: 0x3D5BC4)
    static let typeGold = Color(hex: 0xD0982F)
    static let typeGreen = Color(hex: 0x3DC24B)
    static let typeRed = Color(hex: 0xDB4747)
    static let typePurple = Color(hex: 0x8E22AA)
    static let typeYellow = Color(hex: 0xE8D620)
    static let typeMint = Color(hex: 0x8FC93D)
    static let typeTeal = Color(hex: 0x2FAE9C)
    static let typeCyan = Color(hex: 0x3AA6D9)
    static let typeIndigo = Color(hex: 0x5F55D4)
    static let typePink = Color(hex: 0xD4479C)
    static let typeBrown = Color(hex: 0xA3714A)

    // Sleep mode fills: dim = time asleep, bright = the bed/wake boundary cell
    static let nightDim = Color(hex: 0x3A4A80)
    static let nightBright = Color(hex: 0x5C7BD9)
    static let morningDim = Color(hex: 0x6E551C)
    static let morningBright = Color(hex: 0xDCA232)

    /// SF Symbol name → asset icon, for the fourteen icons that were the
    /// whole set before `IconCatalog` existed. Types and habits saved back
    /// then stored an SF Symbol name; anything picked since stores the asset
    /// name directly, so this map only has to carry the old choices forward.
    static let symbolAssets: [String: String] = [
        "cursorarrow": "IconPointer",
        "video.fill": "IconVideo",
        "pause.fill": "IconPause",
        "cup.and.saucer.fill": "IconCoffee",
        "bolt.fill": "IconZap",
        "face.smiling": "IconSmile",
        "sun.max": "IconSun",
        "moon": "IconMoon",
        "clock": "IconClock",
        "calendar": "IconCalendar",
        "gearshape": "IconSettings",
        "exclamationmark.triangle": "IconAlert",
        "drop": "IconDroplet",
        "heart": "IconHeart",
    ]

    /// Colors offered by StylePicker — the whole block palette, in spectral
    /// order so the swatch rows read as a wheel.
    static let pickerColors: [NamedColor] = [
        .red, .orange, .yellow, .mint, .green, .teal,
        .cyan, .blue, .indigo, .purple, .pink, .brown,
    ]
}

/// Draws a stored icon choice, whichever of the three things it turns out to
/// be: an asset name from `IconCatalog`, an SF Symbol name saved before the
/// catalog existed (mapped onto the asset that replaced it), or an SF Symbol
/// with no asset behind it at all.
struct TypeIcon: View {
    let symbol: String
    var size: CGFloat = 14

    /// The asset this choice draws, or nil when only SF Symbols can serve it.
    /// Shared with the menu bar, which has to build an NSImage rather than a
    /// view but must land on the same icon.
    static func asset(for symbol: String) -> String? {
        if let mapped = Theme.symbolAssets[symbol] { return mapped }
        return IconCatalog.assetNames.contains(symbol) ? symbol : nil
    }

    var body: some View {
        if let asset = Self.asset(for: symbol) {
            Image(asset)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: symbol)
                .font(.system(size: size * 0.9, weight: .semibold))
                .frame(width: size, height: size)
        }
    }
}

/// Bare icon button — the gear, the sheets' close X, the delete-row X. The
/// icon sits alone until hovered, when a chip-colored square fades in behind
/// it so the whole target reads as clickable.
struct IconButton: View {
    let symbol: String
    var size: CGFloat = 17
    /// The hover square's edge.
    var box: CGFloat = 28
    /// How tall the button actually catches a click or a thumb. Taller than
    /// the square it draws where there is room above and below — a finger is
    /// blunter than the mark it aims at — and the square's own height when
    /// there isn't, which is the default.
    var hit: CGFloat? = nil
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            TypeIcon(symbol: symbol, size: size)
                .foregroundStyle(isHovered ? Theme.textPrimary : Theme.textSecondary)
                .frame(width: box, height: box)
                .background(isHovered ? Theme.chip : .clear)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                .frame(height: hit ?? box)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// The date chip the full-screen entry sheets share: shows the picked day and
/// drops a calendar to change it. Only past days can be picked — these sheets
/// record what happened, not plans.
struct DateChip: View {
    let date: Date
    let onPick: (Date) -> Void

    @State private var showPicker = false

    var body: some View {
        Button {
            showPicker.toggle()
        } label: {
            HStack(spacing: 7) {
                TypeIcon(symbol: "calendar", size: 13)
                    .foregroundStyle(Theme.textPrimary)
                Text(date.formatted(.dateTime.month(.abbreviated).day().year()))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.chip)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
        .cadenceDropdown(isPresented: $showPicker, sheetHeight: CadenceDatePicker.panelHeight) {
            CadenceDatePicker(selection: date) { picked in
                showPicker = false
                onPick(picked)
            }
        }
    }
}

/// The checkbox used throughout Settings and the entry sheets.
struct CheckBox: View {
    @Binding var isOn: Bool
    var tint: Color = Theme.accent

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) { isOn.toggle() }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(isOn ? tint : Theme.chip)
                    .frame(width: 26, height: 26)
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.onFill)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// Small dark pill button ("Start Session", "-5m", "Switch", ...).
struct ChipButton: View {
    let label: String
    var prominent: Bool = false
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(prominent ? Theme.onFill : Theme.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(prominent ? Theme.accent : (isHovered ? Theme.chipPressed : Theme.chip))
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

extension View {
    /// Caps a sheet's header or form content to the same column the Day page
    /// reads in, centered; the chrome around it — dividers, the footer bar —
    /// still bleeds to the window edge.
    func sheetContentWidth() -> some View {
        frame(maxWidth: DaySummaryLayout.maxContentWidth)
            .frame(maxWidth: .infinity)
    }
}

/// Full-width Cancel / primary footer used by every bottom sheet.
struct SheetFooter: View {
    let primaryLabel: String
    var primaryEnabled: Bool = true
    var showArrow: Bool = false
    /// The left button's label — "Skip" on the reflection prompt.
    var cancelLabel: String = "Cancel"
    /// The primary button's fill — session sheets pass the selected type's
    /// color so the footer matches the chips above it.
    var tint: Color = Theme.accent

    let onCancel: () -> Void
    let onPrimary: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onCancel) {
                Text(cancelLabel)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.cancelButton)
            }
            .buttonStyle(.plain)
            Button(action: onPrimary) {
                HStack(spacing: 8) {
                    Text(primaryLabel)
                        .font(.system(size: 14, weight: .bold))
                    if showArrow {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 13, weight: .bold))
                    }
                }
                .foregroundStyle(Theme.onFill)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(tint)
                .opacity(primaryEnabled ? 1 : 0.4)
            }
            .buttonStyle(.plain)
            .disabled(!primaryEnabled)
        }
        .frame(height: 48)
    }
}

/// A ChipButton that carries a symbol instead of a word, in the same box —
/// for controls a word would only lengthen, like the session bar's expand and
/// the expanded page's collapse.
struct ChipIconButton: View {
    let symbol: String
    /// Doubles as the tooltip and the accessibility label; a symbol says
    /// nothing on its own.
    let label: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                // Matches a chip's text line, so the two sit at one height.
                .frame(width: 17, height: 17)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(isHovered ? Theme.chipPressed : Theme.chip)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Left-aligned wrapping layout for the session-type chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width == .infinity ? x : width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

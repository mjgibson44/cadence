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

    // Summary status bands: on target / off target / well off target.
    static let statusGood = Color(hex: 0x3DC24B)
    static let statusWarn = Color(hex: 0xD0982F)
    static let statusBad = Color(hex: 0xDB4747)

    // Session type palette (matches the block-colour reference)
    static let typeBlue = Color(hex: 0x3D5BC4)
    static let typeGold = Color(hex: 0xD0982F)
    static let typeGreen = Color(hex: 0x3DC24B)
    static let typeRed = Color(hex: 0xDB4747)
    static let typePurple = Color(hex: 0x8E22AA)
    static let typeYellow = Color(hex: 0xE8D620)

    // Sleep mode fills: dim = time asleep, bright = the bed/wake boundary cell
    static let nightDim = Color(hex: 0x3A4A80)
    static let nightBright = Color(hex: 0x5C7BD9)
    static let morningDim = Color(hex: 0x6E551C)
    static let morningBright = Color(hex: 0xDCA232)

    /// SF Symbol name → custom asset icon. Session type configs store SF
    /// Symbol names (needed for the menu bar); the main UI swaps in the
    /// custom SVG set wherever one exists.
    static let symbolAssets: [String: String] = [
        "cursorarrow": "IconPointer",
        "video.fill": "IconVideo",
        "pause.fill": "IconPause",
        "bolt.fill": "IconZap",
        "face.smiling": "IconSmile",
        "sun.max": "IconSun",
        "moon": "IconMoon",
        "clock": "IconClock",
        "calendar": "IconCalendar",
        "gearshape": "IconSettings",
        "exclamationmark.triangle": "IconAlert",
    ]

    /// Icons offered by StylePicker (habits and session types) — the custom set.
    static let pickerIcons: [String] = [
        "face.smiling", "sun.max", "moon", "cursorarrow", "pause.fill",
        "bolt.fill", "video.fill", "clock", "calendar", "exclamationmark.triangle",
    ]

    /// Colors offered by StylePicker — the block palette.
    static let pickerColors: [NamedColor] = [.orange, .blue, .green, .red, .purple, .yellow]
}

/// Renders the custom SVG icon for an SF Symbol name when one exists,
/// falling back to the symbol itself (e.g. user-added session types).
struct TypeIcon: View {
    let symbol: String
    var size: CGFloat = 14

    var body: some View {
        if let asset = Theme.symbolAssets[symbol] {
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
    /// The hover square's edge; also the button's hit target.
    var box: CGFloat = 28
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            TypeIcon(symbol: symbol, size: size)
                .foregroundStyle(isHovered ? Theme.textPrimary : Theme.textSecondary)
                .frame(width: box, height: box)
                .background(isHovered ? Theme.chip : .clear)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// `IconButton` that drops a menu instead of firing an action — the header's
/// +. Same icon, same hover square, so it sits flush beside the gear rather
/// than as a control of a different kind.
struct IconMenuButton<Content: View>: View {
    let symbol: String
    var size: CGFloat = 17
    var box: CGFloat = 28
    var help: String?
    @ViewBuilder let content: () -> Content
    @State private var isHovered = false

    var body: some View {
        Menu {
            content()
        } label: {
            TypeIcon(symbol: symbol, size: size)
                .foregroundStyle(isHovered ? Theme.textPrimary : Theme.textSecondary)
                .frame(width: box, height: box)
                .background(isHovered ? Theme.chip : .clear)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        // Without both of these the menu draws as a bordered popup button with
        // a chevron, which is not what the rest of the header looks like.
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .frame(width: box, height: box)
        .onHover { isHovered = $0 }
        .help(help ?? "")
    }
}

/// A row of mutually exclusive labeled segments ("Time" | "Sessions" |
/// "Hybrid"): the active one fills amber, the rest stay chip-colored.
struct SegmentedPicker<Option: Hashable>: View {
    let options: [Option]
    let label: (Option) -> String
    @Binding var selection: Option

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                segment(label(option), selected: option == selection) { selection = option }
            }
        }
        .background(Theme.chip)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }

    private func segment(_ text: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(selected ? Theme.onFill : Theme.textSecondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(selected ? Theme.accent : .clear)
        }
        .buttonStyle(.plain)
    }
}

/// The two-option case ("Avg" | "Time") over a Bool binding.
struct SegmentedToggle: View {
    let first: String
    let second: String
    @Binding var isSecondSelected: Bool

    var body: some View {
        SegmentedPicker(options: [false, true], label: { $0 ? second : first },
                        selection: $isSecondSelected)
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

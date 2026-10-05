import SwiftUI

extension View {
    /// Header/title text that shrinks to fit a narrow window rather than
    /// wrapping or truncating.
    func scalableTitle(minScale: CGFloat = 0.6) -> some View {
        lineLimit(1).minimumScaleFactor(minScale)
    }
}

/// The pickers, which are about what the app offers rather than what a
/// colour is. Icons are no longer among them — `IconCatalog` is the list now.
/// The tokens themselves live in `Cadence/Shared/Palette.swift`, which the
/// widget extension compiles too.
extension Theme {
    /// Colors offered by StylePicker — the whole block palette, in spectral
    /// order so the swatch rows read as a wheel.
    static let pickerColors: [NamedColor] = [
        .red, .orange, .yellow, .mint, .green, .teal,
        .cyan, .blue, .indigo, .purple, .pink, .brown,
    ]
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
    /// A prominent chip's fill — a prompt passes the colour of the session
    /// it's about.
    var tint: Color = Theme.accent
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
                .background(prominent ? tint : (isHovered ? Theme.chipPressed : Theme.chip))
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// A chip that opens a menu: its current value and an up-down chevron, in
/// the same chip as `ChipButton` so the two read as one family.
struct MenuChipLabel: View {
    let text: String
    /// Quieter text, for a value that means "nothing chosen".
    var isDimmed: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            Text(text)
                .lineLimit(1)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 10, weight: .semibold))
        }
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(isDimmed ? Theme.textSecondary : Theme.textPrimary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.chip)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }
}

extension View {
    /// The `Menu` settings that let a `MenuChipLabel` draw as itself rather
    /// than as a system pop-up button.
    func menuChipStyle() -> some View {
        menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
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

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

    // MARK: Buttons
    //
    // One convention for every button, after the session row's: a word on a
    // capsule, an icon in a circle, a quiet white wash behind either — or,
    // for the one thing a screen is for, the accent or the session type's
    // own colour, with dark ink on it.

    /// A button's wash, at rest and under the pointer.
    static let control = Color.white.opacity(0.10)
    static let controlHover = Color.white.opacity(0.18)
    /// A button's height, and an icon button's width.
    static let controlHeight: CGFloat = 34
    /// The rounding of things that are toggled rather than pressed — a
    /// checkbox, a choice in a row of them — where a capsule would read as
    /// a button.
    static let toggleRadius: CGFloat = 8
}

/// Bare icon button — the sheets' close X, the delete-row X. The icon sits
/// alone until hovered, when the buttons' wash fades in behind it as a
/// circle so the whole target reads as clickable.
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
                .background(Circle().fill(isHovered ? Theme.control : .clear))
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
            .padding(.horizontal, 12)
            .frame(height: Theme.controlHeight)
            .background(Capsule().fill(Theme.control))
            .contentShape(Capsule())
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
                RoundedRectangle(cornerRadius: Theme.toggleRadius)
                    .fill(isOn ? tint : Theme.control)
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

/// A word on a capsule — the app's button ("+5", "Add Session Type", "Undo").
/// `prominent` fills it for the thing the row is for.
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
                .monospacedDigit()
                .foregroundStyle(prominent ? Theme.onFill : Theme.textPrimary)
                .padding(.horizontal, 12)
                .frame(minWidth: Theme.controlHeight, minHeight: Theme.controlHeight)
                .background(Capsule().fill(prominent ? tint : (isHovered ? Theme.controlHover : Theme.control)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// A capsule that opens a menu: its current value and an up-down chevron, in
/// the same capsule as `ChipButton` so the two read as one family.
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
        .frame(height: Theme.controlHeight)
        .background(Capsule().fill(Theme.control))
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

/// The Cancel and primary pair every full-screen sheet ends with: two
/// capsules side by side across its foot.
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
        HStack(spacing: 10) {
            Button(action: onCancel) {
                Text(cancelLabel)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, Self.labelPadding)
                    .frame(minWidth: Self.minWidth)
                    .frame(height: Self.height)
                    .background(Capsule().fill(Theme.control))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            Button(action: onPrimary) {
                HStack(spacing: 8) {
                    Text(primaryLabel)
                        .font(.system(size: 16, weight: .semibold))
                    if showArrow {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 14, weight: .bold))
                    }
                }
                .foregroundStyle(Theme.onFill)
                .padding(.horizontal, Self.labelPadding)
                .frame(minWidth: Self.minWidth)
                .frame(height: Self.height)
                .background(Capsule().fill(tint))
                .contentShape(Capsule())
                .opacity(primaryEnabled ? 1 : 0.4)
            }
            .buttonStyle(.plain)
            .disabled(!primaryEnabled)
        }
        // Each button as wide as its word, the pair centred, rather than
        // the two stretched edge to edge.
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 12)
        // Opaque, so whatever the sheet scrolls up behind the footer goes
        // under it rather than showing between and around the two buttons.
        .background(Theme.background)
    }

    /// Taller than the other buttons: these two end the sheet, at the foot
    /// of the screen where a thumb is.
    static let height: CGFloat = 50
    /// Room either side of a button's label, and the narrowest a button
    /// gets, so "Save" isn't a pill barely wider than the word.
    static let labelPadding: CGFloat = 28
    static let minWidth: CGFloat = 120
}

/// A ChipButton that carries a symbol instead of a word, in a circle — for
/// controls a word would only lengthen: the session's X and posture, the
/// expanded page's collapse. `tint` fills it for the thing being asked for.
struct ChipIconButton: View {
    let symbol: String
    /// Doubles as the tooltip and the accessibility label; a symbol says
    /// nothing on its own.
    let label: String
    var tint: Color? = nil
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint == nil ? Theme.textPrimary : Theme.onFill)
                .frame(width: Theme.controlHeight, height: Theme.controlHeight)
                .background(Circle().fill(tint ?? (isHovered ? Theme.controlHover : Theme.control)))
                .contentShape(Circle())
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

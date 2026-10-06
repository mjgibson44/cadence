import SwiftUI

/// An icon chip colored to match its item; pressing it opens the shared
/// icon + color picker (used by habit rows, session type rows, and the
/// first-run flow that sets both up).
struct StylePicker: View {
    let icon: String
    let colorName: NamedColor
    let onChange: (String, NamedColor) -> Void

    /// The chip's edge. The settings rows keep it tight; onboarding, which
    /// has the whole screen, draws it larger.
    var box: CGFloat = 26
    var iconSize: CGFloat = 17

    @State private var isOpen = false

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            TypeIcon(symbol: icon, size: iconSize)
                .foregroundStyle(colorName.color)
                .frame(width: box, height: box)
                .background(Theme.control)
                .clipShape(RoundedRectangle(cornerRadius: Theme.toggleRadius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Icon and colour")
        .cadenceDropdown(isPresented: $isOpen, sheetHeight: IconColorPicker.panelHeight) {
            IconColorPicker(icon: icon, colorName: colorName, onChange: onChange)
        }
    }
}

/// The panel behind every icon chip: the whole catalog, grouped and
/// searchable, over the block palette.
///
/// It is searchable because there are now a hundred-odd icons rather than the
/// thirteen that once fitted in a single unlabelled grid — paging a wall of
/// line art looking for "dumbbell" is slower than typing it.
struct IconColorPicker: View {
    let icon: String
    let colorName: NamedColor
    let onChange: (String, NamedColor) -> Void

    @State private var query = ""

    private static let columns = 6
    private static let cell: CGFloat = 34
    private static let gap: CGFloat = 8
    private static let padding: CGFloat = 14
    /// How much of the grid is on screen before it scrolls.
    private static let gridHeight: CGFloat = 244

    static var panelWidth: CGFloat {
        CGFloat(columns) * cell + CGFloat(columns - 1) * gap + 2 * padding
    }
    static var panelHeight: CGFloat {
        // Search field, grid, the divider above the swatches, two swatch rows.
        34 + gap + gridHeight + gap + 1 + gap + 2 * 24 + gap + 2 * padding
    }

    private var grid: [GridItem] {
        Array(repeating: GridItem(.fixed(Self.cell), spacing: Self.gap), count: Self.columns)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Self.gap) {
            searchField
            iconGrid
            Rectangle().fill(Theme.divider).frame(height: 1)
            colorSwatches
        }
        .padding(Self.padding)
        .frame(width: Self.panelWidth)
        .background(Theme.background)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            TypeIcon(symbol: "magnifyingglass", size: 13)
                .foregroundStyle(Theme.textTertiary)
            TextField("Search icons", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textPrimary)
                #if os(iOS)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                #endif
            if !query.isEmpty {
                Button { query = "" } label: {
                    TypeIcon(symbol: "xmark", size: 11)
                        .foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(Capsule().fill(Theme.control))
        .contentShape(Capsule())
    }

    @ViewBuilder
    private var iconGrid: some View {
        let matches = IconCatalog.search(query)
        ScrollView {
            if !query.isEmpty {
                if matches.isEmpty {
                    Text("No icons match “\(query)”.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 6)
                } else {
                    LazyVGrid(columns: grid, spacing: Self.gap) {
                        ForEach(matches, id: \.asset) { entry in
                            iconButton(entry.asset)
                        }
                    }
                }
            } else {
                LazyVStack(alignment: .leading, spacing: Self.gap, pinnedViews: [.sectionHeaders]) {
                    ForEach(IconCatalog.groups, id: \.self) { group in
                        Section {
                            LazyVGrid(columns: grid, spacing: Self.gap) {
                                ForEach(IconCatalog.entries(in: group), id: \.asset) { entry in
                                    iconButton(entry.asset)
                                }
                            }
                        } header: {
                            Text(group.uppercased())
                                .font(.system(size: 11, weight: .bold))
                                .kerning(0.6)
                                .foregroundStyle(Theme.textTertiary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 4)
                                .background(Theme.background)
                        }
                    }
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: Self.gridHeight)
    }

    private func iconButton(_ asset: String) -> some View {
        let selected = TypeIcon.asset(for: icon) == asset
        return Button {
            onChange(asset, colorName)
        } label: {
            TypeIcon(symbol: asset, size: 17)
                .foregroundStyle(selected ? Theme.onFill : Theme.textPrimary)
                .frame(width: Self.cell, height: Self.cell)
                .background(selected ? colorName.color : Theme.control)
                .clipShape(RoundedRectangle(cornerRadius: Theme.toggleRadius))
        }
        .buttonStyle(.plain)
    }

    private var colorSwatches: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(24), spacing: Self.gap), count: 6),
                  spacing: Self.gap) {
            ForEach(Theme.pickerColors, id: \.self) { choice in
                Button {
                    onChange(icon, choice)
                } label: {
                    Circle()
                        .fill(choice.color)
                        .frame(width: 24, height: 24)
                        .overlay {
                            if colorName == choice {
                                Circle().strokeBorder(Color.white, lineWidth: 2)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(choice.rawValue)
            }
        }
    }
}

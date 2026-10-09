import SwiftUI

/// The measures every header row keeps — the Mac's tab row, the Day page's
/// strip, a page's back row — so the rows read as one set: their height, and
/// the square each control draws under itself when hovered. The controls sit
/// flush against each other, so a row reads as one set of controls rather
/// than a handful of scattered icons.
enum DateNavBar {
    static let height: CGFloat = 48
    static let buttonBox: CGFloat = 36
    static let iconSize: CGFloat = 20
    /// What the controls actually catch: the full height of the bar, so a
    /// thumb aimed near an icon rather than at it still lands. Taller than
    /// the hover square on purpose — the square says where the icon is, not
    /// how close you have to get to it.
    static let buttonHit: CGFloat = height
    /// Pulls the end button's box off the gutter so its icon, not its hover
    /// square, lines up with the edge the content below keeps.
    static var edgeInset: CGFloat { (buttonBox - iconSize) / 2 }
}

/// One thing the + menu offers. The menu always offers the same things in
/// the same order; one that can't be done just now is shown disabled rather
/// than left out, so nothing shifts under a finger that knows where to go.
struct AddMenuItem: Identifiable {
    /// What the tile says: the kind of entry — "Sleep", "Session" — or for
    /// the day's own items, what happens to it.
    let title: String
    let icon: String
    let color: Color
    var isEnabled: Bool = true
    let action: () -> Void

    var id: String { title }

    static func all(_ state: AppState) -> [AddMenuItem] {
        day(state) + [
            AddMenuItem(title: "Sleep", icon: "moon", color: Theme.nightBright) {
                state.openSleepEntry()
            },
            AddMenuItem(title: "Habit", icon: "face.smiling", color: Theme.typePurple) {
                state.activePanel = .habitEntry
            },
            AddMenuItem(title: "Session", icon: "clock", color: Theme.accent) {
                state.beginSessionFromMenu()
            },
            AddMenuItem(title: "Entry", icon: "heart", color: Theme.mood) {
                state.beginNewEntry()
            },
        ]
    }

    /// The day's own items: plan it, end it once it's going, and pick it back
    /// up once it's ended. The Mac's alone: the phone doesn't plan the day.
    private static func day(_ state: AppState) -> [AddMenuItem] {
        #if os(macOS)
        let ended = state.isDayEnded
        let started = state.todayContext.startedAt != nil
        return [
            AddMenuItem(title: "Plan Day", icon: "sunrise", color: Theme.accent,
                        isEnabled: !ended) {
                state.openMorningSheet()
            },
            AddMenuItem(title: "End Day", icon: "sunset", color: Theme.nightBright,
                        isEnabled: started && !ended) {
                state.endDay()
            },
            AddMenuItem(title: "Resume Day", icon: "sunrise", color: Theme.accent,
                        isEnabled: ended) {
                state.resumeDay()
            },
        ]
        #else
        return []
        #endif
    }
}

/// The + menu's choices as a grid of rounded tiles, two to a row — each one's
/// icon in its own colour over its name. The phone's sheet and the Mac's
/// popover both show it.
struct AddMenuGrid: View {
    let state: AppState
    let onChoose: (AddMenuItem) -> Void

    static let tileHeight: CGFloat = 78
    static let gap: CGFloat = 10
    static let edge: CGFloat = 20

    /// The grid's height with the air round it.
    static func height(_ state: AppState, top: CGFloat) -> CGFloat {
        let rows = CGFloat((AddMenuItem.all(state).count + 1) / 2)
        return rows * tileHeight + (rows - 1) * gap + top + edge
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: Self.gap),
                            GridItem(.flexible(), spacing: Self.gap)],
                  spacing: Self.gap) {
            ForEach(AddMenuItem.all(state)) { item in
                AddMenuTile(item: item) { onChoose(item) }
            }
        }
    }
}

private struct AddMenuTile: View {
    let item: AddMenuItem
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                TypeIcon(symbol: item.icon, size: 22)
                    .foregroundStyle(item.color)
                Text(item.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .frame(height: AddMenuGrid.tileHeight)
            .background(isHovered ? Theme.chipPressed : Theme.chip)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .disabled(!item.isEnabled)
        .opacity(item.isEnabled ? 1 : 0.35)
        .onHover { isHovered = $0 && item.isEnabled }
        .accessibilityLabel(item.title)
    }
}

#if os(macOS)
/// The Mac's +: a round glass button on its own at the foot of the window,
/// as on the phone, with the menu rising from it as a popover. The phone's +
/// opens `AddMenuCover` instead.
struct AddMenuButton: View {
    let state: AppState
    @State private var isOpen = false
    @State private var isHovered = false

    static let size: CGFloat = 50

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(isHovered || isOpen ? Theme.textPrimary : Theme.textPrimary.opacity(0.85))
                .frame(width: Self.size, height: Self.size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassPill(in: Circle())
        .onHover { isHovered = $0 }
        .help("Add an entry")
        .keyboardShortcut("n", modifiers: .command)
        .cadenceDropdown(isPresented: $isOpen, sheetHeight: AddMenuGrid.height(state, top: AddMenuGrid.edge),
                         upward: true) {
            AddMenuGrid(state: state) { item in
                isOpen = false
                item.action()
            }
            .padding(AddMenuGrid.edge)
            .frame(width: 320)
            .background(Theme.background)
        }
    }

}
#endif

/// The phone's + menu, drawn after the one Messages opens from its +: a pane
/// of glass with the choices down it, each a coloured disc beside its name in
/// large type. It only draws; `AddMenuCover` gives it its finger.
struct AddMenuList: View {
    let items: [AddMenuItem]
    /// The row under the finger, lit.
    var highlighted: String? = nil
    /// For VoiceOver, which picks a row rather than sliding over it.
    var onChoose: (AddMenuItem) -> Void = { _ in }

    static let rowHeight: CGFloat = 60
    static let discSize: CGFloat = 38
    static let width: CGFloat = 280
    static let inset: CGFloat = 12
    static let cornerRadius: CGFloat = 36

    static func height(count: Int) -> CGFloat {
        CGFloat(count) * rowHeight + 2 * inset
    }

    /// The row a point in the list's own space falls on, if it's one that
    /// can be picked.
    static func item(at point: CGPoint, in items: [AddMenuItem]) -> AddMenuItem? {
        guard point.x >= 0, point.x <= width else { return nil }
        let row = Int(((point.y - inset) / rowHeight).rounded(.down))
        guard point.y >= inset, items.indices.contains(row), items[row].isEnabled else { return nil }
        return items[row]
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                row(item)
            }
        }
        .padding(Self.inset)
        .frame(width: Self.width, height: Self.height(count: items.count))
        .modifier(AddMenuGlass(cornerRadius: Self.cornerRadius))
    }

    private func row(_ item: AddMenuItem) -> some View {
        HStack(spacing: 16) {
            Circle()
                .fill(item.color)
                .frame(width: Self.discSize, height: Self.discSize)
                .overlay {
                    TypeIcon(symbol: item.icon, size: 19)
                        .foregroundStyle(.white)
                }
            Text(item.title)
                .font(.system(size: 20))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(height: Self.rowHeight)
        .background {
            if highlighted == item.id {
                RoundedRectangle(cornerRadius: Self.rowHeight / 2)
                    .fill(Theme.textPrimary.opacity(0.12))
            }
        }
        .opacity(item.isEnabled ? 1 : 0.35)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(item.isEnabled ? .isButton : .isStaticText)
        .accessibilityAction { if item.isEnabled { onChoose(item) } }
    }
}

/// The + menu's pane: glass on the 26 releases, a thick material before them.
private struct AddMenuGlass: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(iOS 26, macOS 26, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.stroke(Theme.divider))
        }
    }
}

/// The edge that makes a popover drop *down* from its button. The same value
/// means opposite things per platform: macOS reads it as the anchor edge the
/// popover hangs from (.bottom = below), iOS as the popover's arrow direction
/// (.bottom = arrow down = popover above, clipped by the top of the phone).
enum PopoverEdge {
    #if os(iOS)
    static let downward = Edge.top
    static let upward = Edge.bottom
    #else
    static let downward = Edge.bottom
    static let upward = Edge.top
    #endif
}

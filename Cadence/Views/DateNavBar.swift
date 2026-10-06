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

/// The + menu: a dropdown of the things worth adding, each coloured the way
/// it appears in the day list.
/// One thing the + menu offers.
struct AddMenuItem: Identifiable {
    /// What the tile says: the kind of entry — "Sleep", "Session" — or for
    /// the day's own items, what happens to it.
    let title: String
    let icon: String
    let color: Color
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
            AddMenuItem(title: "Session", icon: "cursorarrow", color: Theme.accent) {
                state.beginSessionFromMenu()
            },
            AddMenuItem(title: "Entry", icon: "heart", color: Theme.mood) {
                state.beginNewEntry()
            },
        ]
    }

    /// The day's own items: plan it, then end it once it's going — or, once
    /// it's ended, pick it back up. The Mac's alone: the phone doesn't plan
    /// the day.
    private static func day(_ state: AppState) -> [AddMenuItem] {
        #if os(macOS)
        if state.isDayEnded {
            return [AddMenuItem(title: "Resume Day", icon: "sunrise", color: Theme.accent) {
                state.resumeDay()
            }]
        }
        var items = [AddMenuItem(title: "Plan Day", icon: "sunrise", color: Theme.accent) {
            state.openMorningSheet()
        }]
        if state.todayContext.startedAt != nil {
            items.append(AddMenuItem(title: "End Day", icon: "sunset", color: Theme.nightBright) {
                state.endDay()
            })
        }
        return items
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
        .onHover { isHovered = $0 }
        .accessibilityLabel(item.title)
    }
}

#if os(macOS)
/// The Mac's +: a round glass button on its own at the foot of the window,
/// as on the phone, with the menu rising from it as a popover. The phone's +
/// opens `AddMenuSheet` instead.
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

/// The phone's + menu: a sheet rising from the + that opened it, its choices
/// as a grid of tiles big enough for a thumb.
struct AddMenuSheet: View {
    let state: AppState
    /// A choice is acted on by whoever presented the sheet, once it's gone —
    /// most open a panel, and one presentation can't start while another is
    /// still leaving.
    let onChoose: (AddMenuItem) -> Void

    /// Clear of the sheet's grabber, so the first row doesn't crowd it.
    static let top: CGFloat = 32

    /// The tiles and the air round them, for the sheet's one detent.
    static func height(_ state: AppState) -> CGFloat {
        AddMenuGrid.height(state, top: top)
    }

    var body: some View {
        AddMenuGrid(state: state, onChoose: onChoose)
            .padding(.horizontal, AddMenuGrid.edge)
            .padding(.top, Self.top)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Theme.background)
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

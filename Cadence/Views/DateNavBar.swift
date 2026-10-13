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
    /// What the row says: what it adds — "Last Night's Sleep", "New
    /// Note" — or for the day's own items, what happens to it.
    let title: String
    let icon: String
    let color: Color
    let action: () -> Void

    var id: String { title }

    /// Only the parts of Lantern that are switched on; a Note is always
    /// offered, since it belongs to the day rather than to any one of them.
    static func all(_ state: AppState) -> [AddMenuItem] {
        let features = state.preferences
        var items = day(state)
        if features.sleepEnabled {
            items.append(AddMenuItem(title: "Last Night's Sleep", icon: "moon", color: Theme.nightBright) {
                state.openSleepEntry()
            })
        }
        if features.habitsEnabled {
            items.append(AddMenuItem(title: "Today's Habits", icon: "face.smiling", color: Theme.typePurple) {
                state.activePanel = .habitEntry
            })
        }
        if features.sessionsEnabled {
            items.append(AddMenuItem(title: "New Session", icon: "cursorarrow", color: Theme.accent) {
                state.beginSessionFromMenu()
            })
        }
        items.append(AddMenuItem(title: "New Note", icon: "IconStickyNote", color: Theme.mood) {
            state.beginNewEntry()
        })
        return items
    }

    /// The day's own items: plan it, then end it once it's going — or, once
    /// it's ended, pick it back up. The Mac's alone: the phone doesn't plan
    /// the day.
    private static func day(_ state: AppState) -> [AddMenuItem] {
        #if os(macOS)
        guard state.preferences.sessionsEnabled else { return [] }
        // Offered whether or not the planner is on: an ended day quiets the
        // suggestions too, and this is the way to have them back.
        if state.isDayEnded {
            return [AddMenuItem(title: "Resume Day", icon: "sunrise", color: Theme.accent) {
                state.resumeDay()
            }]
        }
        guard state.preferences.plansDay else { return [] }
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

/// The + menu's choices stacked in a list, as Messages lays out its own:
/// each row the thing's icon in its own colour, then its name. The phone
/// draws the rows large enough for a thumb; the Mac as compact as a menu's.
struct AddMenuList: View {
    let state: AppState
    let metrics: AddMenuRow.Metrics
    let onChoose: (AddMenuItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(AddMenuItem.all(state)) { item in
                AddMenuRow(item: item, metrics: metrics) { onChoose(item) }
            }
        }
        .padding(metrics.inset)
    }
}

struct AddMenuRow: View {
    let item: AddMenuItem
    let metrics: Metrics
    let action: () -> Void
    @State private var isHovered = false

    /// How big a row draws: a thumb's row on the phone, a menu item's on
    /// the Mac.
    struct Metrics {
        let height: CGFloat
        let badge: CGFloat
        let icon: CGFloat
        let font: CGFloat
        let inset: CGFloat

        static let phone = Metrics(height: 52, badge: 36, icon: 17, font: 17, inset: 8)
        static let mac = Metrics(height: 34, badge: 24, icon: 12, font: 14, inset: 6)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                TypeIcon(symbol: item.icon, size: metrics.icon)
                    .foregroundStyle(item.color)
                    .frame(width: metrics.badge, height: metrics.badge)
                    .background(Circle().fill(item.color.opacity(0.18)))
                Text(item.title)
                    .font(.system(size: metrics.font, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: metrics.height)
            .background(RoundedRectangle(cornerRadius: metrics.height / 2 - 4)
                .fill(isHovered ? Theme.controlHover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(item.title)
    }
}

#if os(macOS)
/// The Mac's +: a round glass button on its own at the foot of the window,
/// as on the phone, with the menu rising from it as a popover the way
/// Messages' does. The phone's + opens `AddMenuPopup` instead.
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
                // + turned to × while the menu is up, as Messages' does.
                .rotationEffect(.degrees(isOpen ? 45 : 0))
                .animation(.spring(duration: 0.32, bounce: 0.2), value: isOpen)
                .frame(width: Self.size, height: Self.size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassPill(in: Circle())
        .onHover { isHovered = $0 }
        .help(isOpen ? "Close" : "Add")
        .keyboardShortcut("n", modifiers: .command)
        .popover(isPresented: $isOpen, arrowEdge: PopoverEdge.upward) {
            AddMenuList(state: state, metrics: .mac) { item in
                isOpen = false
                item.action()
            }
            .frame(width: 220)
        }
    }
}
#endif

/// The phone's + menu, as Messages' rises from its own +: a glass card of
/// rows springing up out of the button. The page stays as it was round it —
/// not blurred or dimmed, not pushed back the way a sheet leaves it — and a
/// tap anywhere off the card puts the menu away.
struct AddMenuPopup: View {
    @Bindable var state: AppState
    /// The height of the row the + sits in, which the card rises clear of.
    var bottomInset: CGFloat = 0

    /// Air between the card and the row under it.
    static let barClearance: CGFloat = 8
    /// In from the edge as far as the + is, so the two line up.
    static let trailing: CGFloat = 16

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if state.isAddMenuOpen {
                // Catches the tap that closes the menu, and nothing else:
                // clear, so the page behind still shows as it was.
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture { state.isAddMenuOpen = false }
                    .accessibilityHidden(true)
                AddMenuCard(state: state) { item in
                    state.isAddMenuOpen = false
                    item.action()
                }
                .padding(.trailing, Self.trailing)
                .padding(.bottom, bottomInset + Self.barClearance)
                .transition(.scale(scale: 0.4, anchor: .bottomTrailing).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.32, bounce: 0.2), value: state.isAddMenuOpen)
    }
}

/// The card itself: the rows on a rounded pane of glass, lifted off the page
/// by a shadow.
struct AddMenuCard: View {
    let state: AppState
    let onChoose: (AddMenuItem) -> Void

    static let width: CGFloat = 260
    private static let shape = RoundedRectangle(cornerRadius: 30)

    var body: some View {
        let list = AddMenuList(state: state, metrics: .phone, onChoose: onChoose)
            .frame(width: Self.width)
        Group {
            if #available(iOS 26, macOS 26, *) {
                list.glassEffect(.regular.tint(Theme.background.opacity(0.55)), in: Self.shape)
            } else {
                list
                    .background(.regularMaterial, in: Self.shape)
                    .overlay(Self.shape.strokeBorder(Theme.divider))
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 20, y: 6)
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

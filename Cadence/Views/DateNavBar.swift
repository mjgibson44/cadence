import SwiftUI

/// The bar under the tabs on every period page: what's being shown on the
/// left, and everything that acts on it on the right — a step back, a step
/// forward (dead once the present is reached, since there is nothing recorded
/// past it), a calendar to jump to a date, the add menu, and settings.
///
/// One bar for every page, so stepping through days, weeks, months and years
/// is the same gesture in the same place. Its height matches the tab row's,
/// and its title starts on the same gutter as the tab labels above it.
struct DateNavBar: View {
    let state: AppState
    /// The lead half of the title: a day's date, a week's range, a year.
    let title: String
    /// The quiet half — a day's weekday. The longer periods have none.
    var subtitle: String? = nil
    /// False on the present, where the arrow has nowhere to go.
    let canGoForward: Bool
    /// What the calendar opens on.
    let selection: Date
    let onBack: () -> Void
    let onForward: () -> Void
    /// The day picked from the calendar. The page decides what to make of it:
    /// the Day page shows that day, the Week page the week holding it.
    let onPick: (Date) -> Void

    static let height: CGFloat = 48
    /// The square each control draws under itself when hovered. They sit
    /// flush against each other, so the row reads as one set of controls
    /// rather than five scattered icons.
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

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: DaySummaryLayout.weekdayGap) {
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .scalableTitle()
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .scalableTitle()
                }
                Spacer(minLength: 12)
                HStack(spacing: 0) {
                    NavArrow(symbol: "chevron.left", isEnabled: true,
                             help: "Back", action: onBack)
                    NavArrow(symbol: "chevron.right", isEnabled: canGoForward,
                             help: "Forward", action: onForward)
                    CalendarPickerButton(selection: selection, onPick: onPick)
                    AddMenuButton(state: state)
                    IconButton(symbol: "gearshape", size: Self.iconSize,
                               box: Self.buttonBox, hit: Self.buttonHit) {
                        state.activePanel = .settings
                    }
                    .help("Settings")
                }
                .padding(.trailing, -Self.edgeInset)
            }
            .padding(.horizontal, 20)
            .frame(height: Self.height)

            Rectangle().fill(Theme.divider).frame(height: 1)
        }
        .background(Theme.background)
    }
}

/// One step arrow. Disabled it stays in place rather than disappearing, so
/// the controls don't shuffle sideways when the page reaches the present.
private struct NavArrow: View {
    let symbol: String
    let isEnabled: Bool
    let help: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            TypeIcon(symbol: symbol, size: DateNavBar.iconSize)
                .foregroundStyle(ink)
                .frame(width: DateNavBar.buttonBox, height: DateNavBar.buttonBox)
                .background(isHovered && isEnabled ? Theme.chip : .clear)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                .frame(height: DateNavBar.buttonHit)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .onHover { isHovered = $0 }
        .help(isEnabled ? help : "")
    }

    private var ink: Color {
        guard isEnabled else { return Theme.textTertiary.opacity(0.5) }
        return isHovered ? Theme.textPrimary : Theme.textSecondary
    }
}

/// The calendar that jumps to a date. Only past days can be picked — the
/// pages show what happened, not what is planned.
private struct CalendarPickerButton: View {
    let selection: Date
    let onPick: (Date) -> Void
    @State private var isOpen = false

    var body: some View {
        IconButton(symbol: "calendar", size: DateNavBar.iconSize,
                   box: DateNavBar.buttonBox, hit: DateNavBar.buttonHit) {
            isOpen.toggle()
        }
        .help("Pick a date")
        .popover(isPresented: $isOpen, arrowEdge: PopoverEdge.downward) {
            DatePicker("", selection: Binding(get: { selection },
                                              set: { isOpen = false; onPick($0) }),
                       in: ...Date(), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .padding(12)
                #if os(iOS)
                .presentationCompactAdaptation(.popover)
                #endif
        }
    }
}

/// The + menu: a dropdown of the things worth adding, each coloured the way
/// it appears in the day list.
struct AddMenuButton: View {
    let state: AppState
    @State private var isOpen = false
    @State private var isHovered = false

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            TypeIcon(symbol: "plus", size: DateNavBar.iconSize)
                .foregroundStyle(isHovered || isOpen ? Theme.textPrimary : Theme.textSecondary)
                .frame(width: DateNavBar.buttonBox, height: DateNavBar.buttonBox)
                .background(isHovered || isOpen ? Theme.chip : .clear)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                .frame(height: DateNavBar.buttonHit)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("Add an entry")
        .popover(isPresented: $isOpen, arrowEdge: PopoverEdge.downward) {
            VStack(alignment: .leading, spacing: 2) {
                row(verb: "Add Entry", name: "Sleep", icon: "moon", color: Theme.nightBright) {
                    state.openSleepEntry()
                }
                row(verb: "Add Entry", name: "Habit", icon: "face.smiling", color: Theme.typePurple) {
                    state.activePanel = .habitEntry
                }
                row(verb: "Start", name: "Session", icon: "cursorarrow", color: Theme.accent) {
                    state.beginSessionFromMenu()
                }
                row(verb: "Add Entry", name: "Mood", icon: "heart", color: Theme.mood) {
                    state.beginNewEntry()
                }
                row(verb: "Add Entry", name: "Food", icon: "drop", color: Theme.food) {
                    state.beginNewEntry(kind: .food)
                }
            }
            .padding(8)
            #if os(iOS)
            .presentationCompactAdaptation(.popover)
            #endif
        }
    }

    private func row(verb: String, name: String, icon: String, color: Color,
                     action: @escaping () -> Void) -> some View {
        MenuRow(verb: verb, name: name, icon: icon, color: color) {
            isOpen = false
            action()
        }
    }
}

/// One + menu row: the quiet verb in a fixed column, then the entry kind in
/// its own color, so the rows read as one aligned table.
private struct MenuRow: View {
    let verb: String
    let name: String
    let icon: String
    let color: Color
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Text(verb)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 74, alignment: .leading)
                HStack(spacing: 8) {
                    TypeIcon(symbol: icon, size: 15)
                    Text(name)
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(color)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(isHovered ? Theme.chip : .clear)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// The edge that makes a popover drop *down* from its button. The same value
/// means opposite things per platform: macOS reads it as the anchor edge the
/// popover hangs from (.bottom = below), iOS as the popover's arrow direction
/// (.bottom = arrow down = popover above, clipped by the top of the phone).
enum PopoverEdge {
    #if os(iOS)
    static let downward = Edge.top
    #else
    static let downward = Edge.bottom
    #endif
}

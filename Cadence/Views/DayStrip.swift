import SwiftUI

/// The Today page's header, as every other page's bar has it: the way back on
/// the left, the day being shown as the page's title in the middle — "Sat,
/// Oct 3" — and on the right the calendar, beside Search and Settings. Away
/// from today, Today sits beside the way back to return in one click.
///
/// It only runs back, never forward: the pages show what happened, and today
/// is the end of it.
struct DayStrip: View {
    let state: AppState

    var body: some View {
        // Periodic so the header rolls over to a new today at midnight.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let today = Calendar.current.startOfDay(for: context.date)
            ZStack {
                Text(Self.title(state.selectedDay))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    // Kept clear of the buttons either side, so a long date
                    // on a phone shrinks rather than running under them.
                    .padding(.horizontal, Self.titleInset)
                HStack(spacing: 8) {
                    GlassIconButton(symbol: "chevron.left", label: "Back to Summary") { goBack() }
                        .frame(width: GlassIconButton.height)
                        .glassPill(in: Circle())
                        #if os(macOS)
                        .keyboardShortcut("[", modifiers: .command)
                        #endif
                    // Today, once you've left it, beside the way back.
                    if state.selectedDay != today {
                        Button {
                            state.selectDay(today)
                        } label: {
                            Text("Today")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 12)
                                .frame(height: GlassIconButton.height)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .glassPill()
                    }
                    Spacer(minLength: 0)
                    DayCalendarButton(state: state)
                        .frame(width: GlassIconButton.height)
                        .glassPill(in: Circle())
                    UtilityButtons(state: state)
                }
                .padding(.horizontal, 16)
            }
            .frame(height: DateNavBar.height + 8)
            .background(Theme.background)
        }
    }

    /// The room either side of the title: the gutter, and the calendar,
    /// Search and Settings at the right — the widest of the two sides.
    private static let titleInset: CGFloat = 16 + GlassIconButton.height + 8 + 88 + 8

    /// "Sat, Oct 3".
    static func title(_ day: Date) -> String {
        day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// Back to Summary, which opened the page.
    private func goBack() {
        #if os(iOS)
        if !state.path.isEmpty { state.path.removeLast() }
        #else
        state.mode = .home
        #endif
    }
}

/// The calendar that jumps to any past date, as one of the header's glass
/// buttons.
private struct DayCalendarButton: View {
    let state: AppState
    @State private var isOpen = false

    var body: some View {
        GlassIconButton(symbol: "calendar", label: "Pick a date") { isOpen.toggle() }
            .cadenceDropdown(isPresented: $isOpen, sheetHeight: CadenceDatePicker.panelHeight) {
                CadenceDatePicker(selection: state.selectedDay) { picked in
                    isOpen = false
                    state.selectDay(picked)
                }
            }
    }
}

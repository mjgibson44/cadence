import SwiftUI

/// The Today page's header, as every other page's bar has it: the way back on
/// the left with the day being shown beside it as the page's title — "Sat,
/// Oct 3" — and on the right the calendar, beside Search and Settings. Away
/// from today, Today follows the title to return in one click.
///
/// It only runs back, never forward: the pages show what happened, and today
/// is the end of it.
struct DayStrip: View {
    let state: AppState

    var body: some View {
        // Periodic so the header rolls over to a new today at midnight.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let today = Calendar.current.startOfDay(for: context.date)
            HStack(spacing: 8) {
                GlassIconButton(symbol: "chevron.left", label: "Back to Home") { goBack() }
                    .frame(width: GlassIconButton.height)
                    .glassPill(in: Circle())
                    #if os(macOS)
                    .keyboardShortcut("[", modifiers: .command)
                    #endif
                // Shrinks rather than running under the buttons when a
                // long date meets a narrow phone.
                Text(Self.title(state.selectedDay))
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.leading, 4)
                // Today, once you've left it, after the title.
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
            .frame(height: DateNavBar.height + 8)
            .background(Theme.background)
        }
    }

    /// "Sat, Oct 3".
    static func title(_ day: Date) -> String {
        day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// Back to Home, which opened the page.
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

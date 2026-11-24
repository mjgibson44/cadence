import SwiftUI

/// The Day page's header, as every other page's bar has it: the day being
/// shown as the page's title — "Sat, Oct 3" — and on the right arrows a day
/// back and forward, then the calendar beside Settings. The arrows are the
/// way back to today too, and so is the Day tab. The page is a tab, so
/// there's no way back to draw.
///
/// It only runs back, never forward: the pages show what happened, and today
/// is the end of it.
struct DayStrip: View {
    let state: AppState

    var body: some View {
        // Periodic so the header rolls over to a new today at midnight.
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            HStack(spacing: 8) {
                // Shrinks rather than running under the buttons when a
                // long date meets a narrow phone.
                Text(Self.title(state.selectedDay))
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.leading, 4)
                Spacer(minLength: 0)
                DayStepButtons(state: state)
                UtilityButtons(state: state, showsCalendar: true)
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
}

/// A day back and a day forward, in one glass pair. Forward rests on today,
/// the last day there is.
struct DayStepButtons: View {
    let state: AppState

    var body: some View {
        HStack(spacing: 0) {
            GlassIconButton(symbol: "chevron.left", label: "Previous day") { state.stepDay(by: -1) }
            GlassIconButton(symbol: "chevron.right", label: "Next day") { state.stepDay(by: 1) }
                .disabled(state.isSelectedDayToday)
                .opacity(state.isSelectedDayToday ? 0.35 : 1)
        }
        .padding(.horizontal, 4)
        .glassPill()
    }
}

/// The calendar that jumps to any past date, as one of the header's glass
/// buttons — or, on the phone, one of its navigation bar's.
struct DayCalendarButton: View {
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

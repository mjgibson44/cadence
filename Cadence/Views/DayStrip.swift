import SwiftUI

/// The Today page's header, on one row: the way back, three days as circles
/// — each its weekday's letter over its date — then the calendar for any date
/// further back, and Search and Settings.
///
/// The three are the day being shown and the days either side of it — or, on
/// today, the two before it — so the left one is always a step back. The
/// day being shown is the filled circle — the accent for today, white for any
/// other — and today keeps the accent when it isn't the one shown. Once today
/// is out of the three, Today comes back to it.
///
/// It only runs back, never forward: the pages show what happened, and today
/// is the end of it.
struct DayStrip: View {
    let state: AppState

    static let dayCount = 3

    var body: some View {
        // Periodic so the strip rolls over to a new today at midnight.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let today = Calendar.current.startOfDay(for: context.date)
            let days = Self.days(around: state.selectedDay, today: today)
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    GlassIconButton(symbol: "chevron.left", label: "Back to Summary") { goBack() }
                        .frame(width: GlassIconButton.height)
                        .glassPill(in: Circle())
                        #if os(macOS)
                        .keyboardShortcut("[", modifiers: .command)
                        #endif
                    HStack(spacing: 4) {
                        ForEach(days, id: \.self) { day in
                            DayCircle(day: day, isToday: day == today,
                                      isSelected: day == state.selectedDay) {
                                state.selectDay(day)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    if !days.contains(today) {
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
                    DayCalendarButton(state: state)
                        .frame(width: GlassIconButton.height)
                        .glassPill(in: Circle())
                    UtilityButtons(state: state)
                }
                .padding(.horizontal, 12)
                .frame(height: DateNavBar.height + 8)
                Rectangle().fill(Theme.divider).frame(height: 1)
            }
            .background(Theme.background)
        }
    }

    /// Back to Summary, which opened the page.
    private func goBack() {
        #if os(iOS)
        if !state.path.isEmpty { state.path.removeLast() }
        #else
        state.mode = .home
        #endif
    }

    /// The three days to show, oldest first: `day` in the middle, or on
    /// today — which has no tomorrow to show — at the end.
    static func days(around day: Date, today: Date, calendar: Calendar = .current) -> [Date] {
        let shown = calendar.startOfDay(for: day)
        let last = shown >= today ? today : calendar.date(byAdding: .day, value: 1, to: shown) ?? today
        return (0..<dayCount).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: last)
        }
    }
}

/// One day: its weekday's letter over its date, in one circle — filled for
/// the day being shown, the accent for today.
private struct DayCircle: View {
    let day: Date
    let isToday: Bool
    let isSelected: Bool
    let action: () -> Void

    static let size: CGFloat = 38

    var body: some View {
        Button(action: action) {
            VStack(spacing: -1) {
                Text(day.formatted(.dateTime.weekday(.narrow)))
                    .font(.system(size: 9, weight: .bold))
                    .opacity(isSelected ? 0.75 : 0.6)
                Text(day.formatted(.dateTime.day()))
                    .font(.system(size: 14, weight: .bold))
                    .monospacedDigit()
            }
            .foregroundStyle(ink)
            .frame(width: Self.size, height: Self.size)
            .background(Circle().fill(fill))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var fill: Color {
        guard isSelected else { return Theme.control }
        return isToday ? Theme.accent : Theme.textPrimary
    }

    private var ink: Color {
        if isSelected { return isToday ? Theme.onFill : Theme.background }
        return isToday ? Theme.accent : Theme.textPrimary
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

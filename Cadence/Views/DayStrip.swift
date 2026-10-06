import SwiftUI

/// The Today page's header, on one row: the way back; three days as circles
/// — each its weekday's letter over its date — with Today and the calendar
/// beside them; and on the right, Search and Settings.
///
/// The three are the latest three days, and stay put as you pick between
/// them. A day further back, picked from the calendar or from search, moves
/// them to that stretch — the day in the middle — until a day outside it is
/// picked in turn. The day being shown is the filled circle — the accent for
/// today, white for any other — and today keeps the accent when it isn't the
/// one shown. Today appears whenever another day is.
///
/// It only runs back, never forward: the pages show what happened, and today
/// is the end of it.
struct DayStrip: View {
    let state: AppState
    /// The last of the three days on show. Nil for the latest three.
    @State private var lastShown: Date?

    static let dayCount = 3

    var body: some View {
        // Periodic so the strip rolls over to a new today at midnight.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let today = Calendar.current.startOfDay(for: context.date)
            let days = Self.days(endingOn: min(lastShown ?? today, today))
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
                    // Today, once you've left it, and the calendar: one group.
                    HStack(spacing: 0) {
                        if state.selectedDay != today {
                            Button {
                                state.selectDay(today)
                            } label: {
                                Text("Today")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Theme.accent)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .padding(.leading, 10)
                                    .padding(.trailing, 2)
                                    .frame(height: GlassIconButton.height)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        DayCalendarButton(state: state)
                    }
                    .padding(.horizontal, state.selectedDay != today ? 4 : 0)
                    .frame(minWidth: GlassIconButton.height)
                    .glassPill()
                    Spacer(minLength: 0)
                    UtilityButtons(state: state)
                }
                .padding(.horizontal, 12)
                .frame(height: DateNavBar.height + 8)
                Rectangle().fill(Theme.divider).frame(height: 1)
            }
            .background(Theme.background)
            .onAppear { follow(state.selectedDay, today: today) }
            .onChange(of: state.selectedDay) { _, day in follow(day, today: today) }
        }
    }

    /// Moves the three to a day picked outside them — that day in the middle,
    /// or at the end if it's today — and leaves them where they are for one
    /// already on show.
    private func follow(_ day: Date, today: Date) {
        let shownEnd = min(lastShown ?? today, today)
        guard !Self.days(endingOn: shownEnd).contains(day) else { return }
        let next = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day
        lastShown = next >= today ? nil : next
    }

    /// Back to Summary, which opened the page.
    private func goBack() {
        #if os(iOS)
        if !state.path.isEmpty { state.path.removeLast() }
        #else
        state.mode = .home
        #endif
    }

    /// Three days, oldest first, ending on `last`.
    static func days(endingOn last: Date, calendar: Calendar = .current) -> [Date] {
        (0..<dayCount).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: calendar.startOfDay(for: last))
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

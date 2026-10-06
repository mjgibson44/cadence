import SwiftUI

/// The Day page's header, after the Calendar app's day view: the day being
/// shown written out in full, the way to jump to any date, and under them the
/// last fourteen days as a strip — weekday over date, the chosen one in a
/// filled circle — seven at a time, ending on today. The Mac keeps a step back
/// and forward beside the calendar too, for a mouse with no sideways swipe.
///
/// It only runs back, never forward: the pages show what happened, and today
/// is the end of it. A day older than the strip is reached through the
/// calendar; while one is shown, nothing in the strip is circled.
struct DayStrip: View {
    let state: AppState
    /// Which seven days are in view: 1 for the week ending today, 0 for the
    /// one before it.
    @State private var page: Int? = 1

    /// The days the strip runs over, oldest first, as one rolling window like
    /// the 14-day summary's.
    static let dayCount = 14
    static let daysPerPage = 7

    var body: some View {
        // Periodic so the strip rolls over to a new today at midnight.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let today = Calendar.current.startOfDay(for: context.date)
            VStack(spacing: 0) {
                header(today: today)
                strip(days: Self.days(endingOn: today), today: today)
                    .padding(.bottom, 10)
                Rectangle().fill(Theme.divider).frame(height: 1)
            }
            .background(Theme.background)
        }
        .onAppear { page = Self.page(for: state.selectedDay) ?? page }
        .onChange(of: state.selectedDay) { _, day in
            // A day picked elsewhere — from search, the calendar, or a new
            // morning — brings its week into view.
            if let target = Self.page(for: day), target != page {
                withAnimation(.easeInOut(duration: 0.25)) { page = target }
            }
        }
    }

    /// "Monday, October 5" on the left; on the right the ways to move —
    /// back to Today once you've left it, the calendar (and on the Mac a
    /// step either way), as one small glass group — and Search and Settings,
    /// as every page has them.
    private func header(today: Date) -> some View {
        HStack(spacing: 8) {
            Text(state.selectedDay.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .scalableTitle()
            if state.selectedDay != today,
               Calendar.current.component(.year, from: state.selectedDay)
                != Calendar.current.component(.year, from: today) {
                Text(state.selectedDay.formatted(.dateTime.year()))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 4)
            if state.selectedDay != today {
                Button {
                    state.selectDay(today)
                } label: {
                    Text("Today")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 12)
                        .frame(height: GlassIconButton.height)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassPill()
            }
            HStack(spacing: 0) {
                #if os(macOS)
                GlassIconButton(symbol: "chevron.left", label: "Back a day") { state.stepDay(by: -1) }
                GlassIconButton(symbol: "chevron.right", label: "Forward a day") { state.stepDay(by: 1) }
                    .disabled(state.selectedDay == today)
                    .opacity(state.selectedDay == today ? 0.35 : 1)
                #endif
                DayCalendarButton(state: state)
            }
            .padding(.horizontal, 4)
            .glassPill()
            UtilityButtons(state: state)
        }
        .padding(.horizontal, 16)
        .frame(height: DateNavBar.height + 8)
    }

    /// Two pages of seven, paged sideways, opening on the week ending today.
    private func strip(days: [Date], today: Date) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 0) {
                ForEach(0..<Self.dayCount / Self.daysPerPage, id: \.self) { index in
                    HStack(spacing: 0) {
                        ForEach(days[index * Self.daysPerPage ..< (index + 1) * Self.daysPerPage], id: \.self) { day in
                            DayStripCell(day: day,
                                         isToday: day == today,
                                         isSelected: day == state.selectedDay) {
                                state.selectDay(day)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.horizontal, 12)
                    .containerRelativeFrame(.horizontal)
                    .id(index)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $page)
        .defaultScrollAnchor(.trailing)
        // A sideways scroller takes all the height it's offered; the strip
        // needs only its own.
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The window's days, oldest first, ending on `today`.
    static func days(endingOn today: Date, calendar: Calendar = .current) -> [Date] {
        (0..<dayCount).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: today)
        }
    }

    /// The page holding `day`, or nil when it's older than the strip runs.
    static func page(for day: Date, today: Date = Date(), calendar: Calendar = .current) -> Int? {
        let start = calendar.startOfDay(for: today)
        guard let back = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: start).day,
              (0..<dayCount).contains(back) else { return nil }
        return (dayCount - 1 - back) / daysPerPage
    }
}

/// One day in the strip: its weekday's letter over its date. The day being
/// shown sits in a filled circle — the accent for today, white for any other
/// — and today keeps the accent on its number when it isn't the one shown.
private struct DayStripCell: View {
    let day: Date
    let isToday: Bool
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Text(day.formatted(.dateTime.weekday(.narrow)))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Text(day.formatted(.dateTime.day()))
                    .font(.system(size: 19, weight: isSelected || isToday ? .bold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(numberColor)
                    .frame(width: 38, height: 38)
                    .background {
                        if isSelected {
                            Circle().fill(isToday ? Theme.accent : Theme.textPrimary)
                        }
                    }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var numberColor: Color {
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

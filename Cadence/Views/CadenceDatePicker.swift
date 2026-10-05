import SwiftUI

/// A month grid in the app's own language: square cells on an even field,
/// the same two-point radius everything else uses, the accent for the day
/// you are on.
///
/// Replaces `DatePicker(.graphical)`, which brought its own rounded, blue,
/// system-styled calendar into a page built out of grey squares — and which,
/// forced into a popover on a phone, was the control that didn't respond at
/// all.
struct CadenceDatePicker: View {
    /// The day currently shown, and what the grid opens on.
    let selection: Date
    /// The latest day that may be picked. These pages show what happened, so
    /// it is normally today.
    var latest: Date = Date()
    let onPick: (Date) -> Void

    /// One cell, and the air around it. Seven of them plus the gaps is what
    /// sets the panel's width.
    private static let cellWidth: CGFloat = 34
    private static let cellHeight: CGFloat = 30
    private static let gap: CGFloat = 4
    private static let padding: CGFloat = 14

    /// What `cadenceDropdown` needs to size the phone's sheet: the header,
    /// the weekday row, six week rows, the footer, and the padding around
    /// the lot.
    static var panelWidth: CGFloat { 7 * cellWidth + 6 * gap + 2 * padding }
    static var panelHeight: CGFloat {
        DateNavBar.buttonBox + gap + cellHeight + gap
            + 6 * (cellHeight + gap) + 30 + 2 * padding
    }

    /// The month being browsed, which is not the selection: paging to
    /// November doesn't pick a day in it.
    @State private var visibleMonth: Date

    private var calendar: Calendar { Calendar.current }

    init(selection: Date, latest: Date = Date(), onPick: @escaping (Date) -> Void) {
        self.selection = selection
        self.latest = latest
        self.onPick = onPick
        _visibleMonth = State(initialValue: MonthRows.start(ofMonthContaining: selection))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Self.gap) {
            header
            weekdayRow
            grid
            footer
        }
        .padding(Self.padding)
        .frame(width: Self.panelWidth)
        .background(Theme.background)
        // A month with five weeks and one with six would otherwise resize the
        // whole panel as you page through the year.
        .onChange(of: selection) { _, new in
            visibleMonth = MonthRows.start(ofMonthContaining: new)
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text(visibleMonth.formatted(.dateTime.month(.wide).year()))
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .scalableTitle()
            Spacer(minLength: 8)
            monthArrow("chevron.left", isEnabled: true) { step(-1) }
            monthArrow("chevron.right", isEnabled: canStepForward) { step(1) }
        }
        .frame(height: DateNavBar.buttonBox)
    }

    private var weekdayRow: some View {
        HStack(spacing: Self.gap) {
            ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: Self.cellWidth, height: Self.cellHeight)
            }
        }
    }

    private var grid: some View {
        VStack(spacing: Self.gap) {
            ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                HStack(spacing: Self.gap) {
                    ForEach(week, id: \.timeIntervalSince1970) { day in
                        dayCell(day)
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Spacer(minLength: 0)
            ChipButton(label: "Today") { onPick(calendar.startOfDay(for: Date())) }
        }
        .frame(height: 30)
    }

    private func dayCell(_ day: Date) -> some View {
        let isSelectable = day <= calendar.startOfDay(for: latest)
        let isSelected = calendar.isDate(day, inSameDayAs: selection)
        let isToday = calendar.isDateInToday(day)
        let isThisMonth = calendar.isDate(day, equalTo: visibleMonth, toGranularity: .month)
        return Button {
            onPick(day)
        } label: {
            Text("\(calendar.component(.day, from: day))")
                .font(.system(size: 14, weight: isSelected || isToday ? .bold : .regular))
                .monospacedDigit()
                .foregroundStyle(ink(isSelected: isSelected, isSelectable: isSelectable,
                                     isThisMonth: isThisMonth))
                .frame(width: Self.cellWidth, height: Self.cellHeight)
                .background(fill(isSelected: isSelected, isSelectable: isSelectable,
                                 isThisMonth: isThisMonth))
                .overlay {
                    if isToday && !isSelected {
                        RoundedRectangle(cornerRadius: Theme.radius)
                            .strokeBorder(Theme.accent, lineWidth: 1)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isSelectable)
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
    }

    private func ink(isSelected: Bool, isSelectable: Bool, isThisMonth: Bool) -> Color {
        if isSelected { return Theme.onFill }
        guard isSelectable else { return Theme.textTertiary.opacity(0.4) }
        return isThisMonth ? Theme.textPrimary : Theme.textTertiary
    }

    private func fill(isSelected: Bool, isSelectable: Bool, isThisMonth: Bool) -> Color {
        if isSelected { return Theme.accent }
        guard isSelectable, isThisMonth else { return .clear }
        return Theme.cellEmpty
    }

    private func monthArrow(_ symbol: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            TypeIcon(symbol: symbol, size: 15)
                .foregroundStyle(isEnabled ? Theme.textSecondary : Theme.textTertiary.opacity(0.5))
                .frame(width: DateNavBar.buttonBox, height: DateNavBar.buttonBox)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }

    // MARK: - Geometry

    /// Six rows always, so the panel is one height whatever month it shows.
    private var weeks: [[Date]] {
        let firstOfMonth = visibleMonth
        let leading = (calendar.component(.weekday, from: firstOfMonth) - calendar.firstWeekday + 7) % 7
        let start = calendar.date(byAdding: .day, value: -leading, to: firstOfMonth) ?? firstOfMonth
        return (0..<6).map { row in
            (0..<7).compactMap { column in
                calendar.date(byAdding: .day, value: row * 7 + column, to: start)
            }
        }
    }

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let offset = calendar.firstWeekday - 1
        return (0..<7).map { symbols[($0 + offset) % 7] }
    }

    private var canStepForward: Bool {
        visibleMonth < MonthRows.start(ofMonthContaining: latest)
    }

    private func step(_ months: Int) {
        guard let stepped = calendar.date(byAdding: .month, value: months, to: visibleMonth) else { return }
        visibleMonth = min(stepped, MonthRows.start(ofMonthContaining: latest))
    }
}

extension View {
    /// A panel hung off a control: a popover where one can sit beside its
    /// button, and a bottom sheet on a phone, where it can't.
    ///
    /// A popover forced onto a compact iPhone width — which is what
    /// `presentationCompactAdaptation(.popover)` does — gets squeezed against
    /// the edge of the screen, and a control inside it stops taking taps.
    /// Everything that drops a panel goes through here so none of them can
    /// pick that up again.
    /// `upward` for a button at the foot of the window, whose panel has no
    /// room below it.
    func cadenceDropdown<Panel: View>(
        isPresented: Binding<Bool>,
        sheetHeight: CGFloat,
        upward: Bool = false,
        @ViewBuilder panel: @escaping () -> Panel
    ) -> some View {
        modifier(CadenceDropdown(isPresented: isPresented, sheetHeight: sheetHeight,
                                 edge: upward ? PopoverEdge.upward : PopoverEdge.downward, panel: panel))
    }
}

private struct CadenceDropdown<Panel: View>: ViewModifier {
    @Binding var isPresented: Bool
    let sheetHeight: CGFloat
    let edge: Edge
    @ViewBuilder var panel: () -> Panel

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS)
        if sizeClass == .compact {
            content.sheet(isPresented: $isPresented) {
                ScrollView {
                    panel()
                        .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .presentationDetents([.height(sheetHeight)])
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.background)
                .preferredColorScheme(.dark)
            }
        } else {
            content.popover(isPresented: $isPresented, arrowEdge: edge) {
                panel().presentationCompactAdaptation(.popover)
            }
        }
        #else
        content.popover(isPresented: $isPresented, arrowEdge: edge) {
            panel()
        }
        #endif
    }
}

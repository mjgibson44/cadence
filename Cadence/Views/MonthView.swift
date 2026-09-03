import SwiftUI

/// The Month page: the Week page over a longer stretch — one calendar month
/// at a time, with the same totals, the same habits and the same day
/// timelines. Its habits run down a single column, since a month of day cells
/// takes the width a second column would have used, and its day rows break
/// into weeks so thirty of them can still be read.
struct MonthView: View {
    @Bindable var state: AppState

    var body: some View {
        let month = MonthRows.row(containing: state.selectedMonthStart)
        VStack(spacing: 0) {
            DateNavBar(
                state: state,
                title: month.label,
                canGoForward: !state.isSelectedMonthCurrent,
                selection: month.start,
                onBack: { state.stepMonth(by: -1) },
                onForward: { state.stepMonth(by: 1) },
                onPick: { state.selectMonth(containing: $0) }
            )

            // Paged by the finger: the months either side are drawn beside
            // this one and dragged in.
            PeriodPager(state: state) { offset, size in
                ScrollView {
                    // Periodic so today's row creeps forward without any
                    // interaction.
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        PeriodCard(state: state, kind: .month,
                                   period: MonthRows.row(containing: state.monthStart(offsetBy: offset)),
                                   statsByDay: state.statsByDay,
                                   pageWidth: size.width, now: context.date)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

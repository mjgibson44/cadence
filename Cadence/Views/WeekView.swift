import SwiftUI

/// The Week page: one Monday-to-Sunday week at a time — its sleep, its
/// habits, the habits kept every day, over the seven day timelines it's made
/// of. The bar at the top says which week it is and steps between them.
struct WeekView: View {
    @Bindable var state: AppState

    var body: some View {
        let week = WeekRows.row(containing: state.selectedWeekStart)
        VStack(spacing: 0) {
            DateNavBar(
                state: state,
                title: week.label,
                canGoForward: !state.isSelectedWeekCurrent,
                selection: week.start,
                onBack: { state.stepWeek(by: -1) },
                onForward: { state.stepWeek(by: 1) },
                onPick: { state.selectWeek(containing: $0) }
            )

            // Paged by the finger: the weeks either side are drawn beside
            // this one and dragged in.
            PeriodPager(state: state) { offset, size in
                ScrollView {
                    // Periodic so today's row creeps forward without any
                    // interaction.
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        PeriodCard(state: state, kind: .week,
                                   period: WeekRows.row(containing: state.weekStart(offsetBy: offset)),
                                   statsByDay: state.statsByDay,
                                   pageWidth: size.width, now: context.date)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

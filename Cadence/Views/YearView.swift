import SwiftUI

/// The Year page: the same card again over a calendar year — the year's
/// sleep and habit totals, every habit as one continuous bar of the days it
/// was kept, and all 365 day timelines grouped into their months.
struct YearView: View {
    @Bindable var state: AppState

    var body: some View {
        let year = YearRows.row(containing: state.selectedYearStart)
        VStack(spacing: 0) {
            DateNavBar(
                state: state,
                title: year.label,
                canGoForward: !state.isSelectedYearCurrent,
                selection: year.start,
                onBack: { state.stepYear(by: -1) },
                onForward: { state.stepYear(by: 1) },
                onPick: { state.selectYear(containing: $0) }
            )

            GeometryReader { geo in
                ScrollView {
                    // Periodic so today's row creeps forward without any
                    // interaction.
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        PeriodCard(state: state, kind: .year, period: year,
                                   statsByDay: state.statsByDay,
                                   pageWidth: geo.size.width, now: context.date)
                    }
                }
            }
            .periodSlide(direction: state.periodStepDirection, key: year.start)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

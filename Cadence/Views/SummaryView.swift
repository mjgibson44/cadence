import SwiftUI

/// A summary page: one card over a stretch of days running up to today — its
/// sleep, its habits, what each session type came to, and the day timelines
/// under them.
///
/// There is nothing to step through and nothing to pick, so unlike the Day
/// page it carries no date bar: the window is the last fourteen days, the
/// last thirty, or everything on record — or, from the phone's Home, the last
/// seven — and all of them end at this moment.
struct SummaryView: View {
    @Bindable var state: AppState
    let kind: PeriodKind
    /// The window's length, or nil for the All page, which runs from the
    /// first day anything was recorded.
    let trailingDays: Int?

    var body: some View {
        PeriodPage { size in
            ScrollView {
                // Periodic so today's row creeps forward without any
                // interaction — and so the window rolls over at midnight.
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    PeriodCard(state: state, kind: kind,
                               period: period(now: context.date),
                               statsByDay: state.statsByDay,
                               pageWidth: size.width, now: context.date)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func period(now: Date) -> PeriodRow {
        guard let trailingDays else {
            return AllTimeRows.row(from: state.firstRecordedDay, today: now)
        }
        return TrailingRows.row(days: trailingDays, today: now)
    }
}

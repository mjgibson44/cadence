import SwiftUI
import WidgetKit

@main
struct CadenceWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()          // H7 — habits and the running session
        HabitsTodayWidget()    // H1 — today's habits, tickable
        HabitWeekWidget()      // B2 / H6 — each habit's week
        HabitTrailWidget()     // Home's Habits card
        SleepCardWidget()      // Home's Sleep card
        SessionsCardWidget()   // Home's Sessions card
        SummaryCardWidget()    // Home's Summary card
        WeekWidget()           // B1 / C1 — seven day ribbons
        WeekCardWidget()       // D1 — the Week page
        TodayColumnWidget()    // A1 — the Day page's hour column
        DayRibbonWidget()      // A4 — the day on one track
        SessionLiveActivity()  // the running session: Lock Screen, Island, StandBy
    }
}

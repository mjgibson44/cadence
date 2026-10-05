#if os(macOS)
import SwiftUI

/// "Pause" for the autopilot: an hour, until the next few hours, or the rest
/// of today. Handing the day back should be one tap wherever the autopilot
/// shows itself — an autopilot you can't easily stop is one people turn off.
struct PilotPauseMenu: View {
    let state: AppState

    var body: some View {
        Menu {
            Button("For an hour") { state.pausePilot(until: Date().addingTimeInterval(60 * 60)) }
            ForEach(Self.nextHours(), id: \.self) { hour in
                Button("Until \(TimeFormatting.compactClock(of: hour))") { state.pausePilot(until: hour) }
            }
            Button("For the rest of today") {
                let tomorrow = Calendar.current.date(byAdding: .day, value: 1,
                                                     to: Calendar.current.startOfDay(for: Date()))
                state.pausePilot(until: tomorrow ?? Date().addingTimeInterval(12 * 60 * 60))
            }
        } label: {
            MenuChipLabel(text: "Pause")
        }
        .menuChipStyle()
        .accessibilityLabel("Pause autopilot")
    }

    /// The next three whole hours after the coming one.
    private static func nextHours(from now: Date = Date()) -> [Date] {
        let top = AppState.nextTopOfHour(from: now)
        return (1...3).compactMap { Calendar.current.date(byAdding: .hour, value: $0, to: top) }
    }
}
#endif

import SwiftUI

struct UntilNextEventButton: View {
    let calendarService: CalendarService
    let action: () -> Void

    var body: some View {
        if let duration = calendarService.durationUntilNextEvent,
           let event = calendarService.nextEvent {
            let minutes = Int(duration / 60)
            Button(action: action) {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.caption)
                    Text("Until \(event.title ?? "next event") (\(TimeFormatting.durationLabel(minutes: minutes)))")
                        .font(.caption)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .frame(height: Constants.UI.durationButtonHeight)
                .background(Color.orange.opacity(0.15))
                .foregroundStyle(.orange)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}

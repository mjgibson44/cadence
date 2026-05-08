import SwiftUI

struct NextEventBanner: View {
    let calendarService: CalendarService

    var body: some View {
        if let event = calendarService.nextEvent,
           let minutesUntil = calendarService.minutesUntilNextEvent {
            HStack(spacing: 8) {
                Image(systemName: "calendar")
                    .font(.caption)
                    .foregroundStyle(.orange)

                Text(event.title ?? "Upcoming Event")
                    .font(.caption.weight(.medium))
                    .lineLimit(1)

                Text("in \(TimeFormatting.durationLabel(minutes: minutesUntil))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Spacer()

                Text(TimeFormatting.eventTime(event.startDate))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.orange.opacity(0.08))
            )
        }
    }
}

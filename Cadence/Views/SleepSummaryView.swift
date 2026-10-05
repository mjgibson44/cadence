#if os(iOS)
import SwiftUI

/// Two weeks of nights, from the phone's Home: what they averaged — how long,
/// to bed when, up when — then each night newest first, its bedtime-to-wake
/// bar on one evening-to-noon axis shared by every row, so a late night
/// reads as one at a glance. A night with nothing logged keeps its row. Tap a
/// night to fill it in or change it.
struct SleepSummaryView: View {
    let state: AppState

    static let nightCount = 14
    /// The axis every row shares: 8pm the evening before to noon.
    static let axis = (start: -240, end: 720)

    var body: some View {
        ScrollView {
            // Periodic so the window rolls over at midnight.
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let nights = HomeSummary.nights(count: Self.nightCount, sleepStore: state.sleepStore,
                                                today: context.date)
                VStack(alignment: .leading, spacing: 0) {
                    averages(nights)
                        .padding(.bottom, 24)
                    axisLabels
                        .padding(.bottom, 8)
                    VStack(spacing: 0) {
                        ForEach(nights.reversed()) { night in
                            row(night, today: context.date)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
        }
        .background(Theme.background.ignoresSafeArea())
    }

    // MARK: - The averages

    private func averages(_ nights: [HomeSummary.Night]) -> some View {
        let logged = nights.filter { $0.minutes != nil }
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Average")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Text(HomeSummary.average(nights.map(\.minutes)).map(TimeFormatting.durationLabel) ?? "—")
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.nightBright)
                Text("\(logged.count) of \(nights.count) nights logged")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
            }
            HStack(spacing: 28) {
                stat("Bedtime", HomeSummary.average(logged.map(\.bedMinutes)).map(Self.clock))
                stat("Wake", HomeSummary.average(logged.map(\.wakeMinutes)).map(Self.clock))
                stat("Longest", logged.compactMap(\.minutes).max().map(TimeFormatting.durationLabel))
            }
        }
    }

    private func stat(_ label: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            Text(value ?? "—")
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
        }
    }

    // MARK: - The nights

    private static let dateWidth: CGFloat = 58
    private static let hoursWidth: CGFloat = 62

    private var axisLabels: some View {
        HStack(spacing: 12) {
            Color.clear.frame(width: Self.dateWidth, height: 1)
            HStack(spacing: 0) {
                ForEach(["8p", "12a", "4a", "8a", "12p"].indices, id: \.self) { index in
                    if index > 0 { Spacer(minLength: 0) }
                    Text(["8p", "12a", "4a", "8a", "12p"][index])
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            Color.clear.frame(width: Self.hoursWidth, height: 1)
        }
    }

    private func row(_ night: HomeSummary.Night, today: Date) -> some View {
        Button {
            state.openSleepEntry(for: night.date)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(Calendar.current.isDate(night.date, inSameDayAs: today)
                         ? "Today" : night.date.formatted(.dateTime.weekday(.abbreviated)))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(night.date.formatted(.dateTime.month(.abbreviated).day()))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
                .frame(width: Self.dateWidth, alignment: .leading)
                NightTrack(night: night)
                    .frame(height: 14)
                Text(night.minutes.map(TimeFormatting.durationLabel) ?? "—")
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(night.minutes == nil ? Theme.textTertiary : Theme.textPrimary)
                    .frame(width: Self.hoursWidth, alignment: .trailing)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.divider).frame(height: 1)
        }
        .accessibilityLabel("\(night.date.formatted(.dateTime.weekday(.wide).month(.wide).day())), "
                            + (night.minutes.map(TimeFormatting.durationLabel) ?? "nothing logged"))
    }

    /// "10:42pm", "6:58am" — standing alone, a time needs its half of the
    /// day. A bedtime before midnight is stored negative.
    static func clock(_ minutes: Int) -> String {
        let normalized = ((minutes % 1440) + 1440) % 1440
        return TimeFormatting.compactClock(minutesFromMidnight: normalized) + (normalized < 720 ? "am" : "pm")
    }
}

/// One night on the shared axis: the track, midnight marked, and the night
/// from bedtime to wake. With only one end logged, that end is a tick.
private struct NightTrack: View {
    let night: HomeSummary.Night

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3).fill(Theme.cellEmpty)
                Rectangle()
                    .fill(Theme.divider)
                    .frame(width: 1)
                    .offset(x: x(0, width))
                if let bed = night.bedMinutes, let wake = night.wakeMinutes, wake > bed {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Theme.nightBright)
                        .frame(width: max(3, x(wake, width) - x(bed, width)))
                        .offset(x: x(bed, width))
                } else if let end = night.bedMinutes ?? night.wakeMinutes {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Theme.nightBright)
                        .frame(width: 3)
                        .offset(x: x(end, width))
                }
            }
        }
    }

    private func x(_ minutes: Int, _ width: CGFloat) -> CGFloat {
        let axis = SleepSummaryView.axis
        let clamped = min(max(minutes, axis.start), axis.end)
        return width * CGFloat(clamped - axis.start) / CGFloat(axis.end - axis.start)
    }
}
#endif

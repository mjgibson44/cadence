import SwiftUI

/// Four weeks of nights, from Home: what they averaged — how long,
/// to bed when, up when — then each night newest first, its bedtime-to-wake
/// bar on one evening-to-noon axis shared by every row, so a late night
/// reads as one at a glance. A night with nothing logged keeps its row. Tap a
/// night to fill it in or change it. Until last night is in, a card at the
/// top asks for it.
struct SleepSummaryView: View {
    let state: AppState
    /// Scrolls away with the nights.
    var header: AnyView? = nil

    static let nightCount = 28
    /// The axis every row shares: 8pm the evening before to noon.
    static let axis = (start: -240, end: 720)
    static let maxWidth: CGFloat = 640

    var body: some View {
        ScrollView {
            header
            // Periodic so the window rolls over at midnight.
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let nights = HomeSummary.nights(count: Self.nightCount, sleepStore: state.sleepStore,
                                                today: context.date)
                // Locked, the averages are the open fortnight's nights, and
                // the nights before it give way to a line saying why.
                let lockedBefore = state.historyLockedBefore(now: context.date)
                let isLocked = { (night: HomeSummary.Night) in lockedBefore.map { night.date < $0 } ?? false }
                VStack(alignment: .leading, spacing: 0) {
                    if !Self.isLogged(state.sleepStore.entry(for: DayRows.key(for: context.date))) {
                        TodaySleepPrompt { state.openSleepEntry() }
                            .padding(.bottom, 24)
                    }
                    if let lockedBefore {
                        UnlockStrip(state: state, lockedBefore: lockedBefore)
                            .padding(.bottom, 24)
                    }
                    averages(nights.filter { !isLocked($0) })
                        .padding(.bottom, 24)
                    axisLabels
                        .padding(.bottom, 8)
                    VStack(spacing: 0) {
                        ForEach(nights.reversed().filter { !isLocked($0) }) { night in
                            row(night, today: context.date)
                        }
                        if let lockedBefore {
                            LockedRowsNote(count: nights.filter(isLocked).count, noun: "night",
                                           lockedBefore: lockedBefore)
                                .padding(.top, 10)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                // Past this a wide window centres the nights rather than
                // stretching them across it.
                .frame(maxWidth: Self.maxWidth)
                .frame(maxWidth: .infinity)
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
    static let hoursWidth: CGFloat = 62

    private var axisLabels: some View {
        HStack(spacing: 12) {
            Color.clear.frame(width: Self.dateWidth, height: 1)
            NightAxisLabels()
            Color.clear.frame(width: Self.hoursWidth, height: 1)
        }
    }

    private func row(_ night: HomeSummary.Night, today: Date) -> some View {
        Button {
            state.openSleepEntry(for: night.date)
        } label: {
            HStack(spacing: 12) {
                // One line, so twenty-eight rows stay short: today by name,
                // any other night by its date.
                Text(Calendar.current.isDate(night.date, inSameDayAs: today)
                     ? "Today" : night.date.formatted(.dateTime.month(.abbreviated).day()))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .frame(width: Self.dateWidth, alignment: .leading)
                NightTrack(night: night)
                    .frame(height: 14)
                Text(night.minutes.map(TimeFormatting.durationLabel) ?? "—")
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(night.minutes == nil ? Theme.textTertiary : Theme.textPrimary)
                    .frame(width: Self.hoursWidth, alignment: .trailing)
            }
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(night.date.formatted(.dateTime.weekday(.wide).month(.wide).day())), "
                            + (night.minutes.map(TimeFormatting.durationLabel) ?? "nothing logged"))
    }

    /// Whether a morning has its night in: either end of it set. Notes alone
    /// don't count — the night itself is still to be said.
    static func isLogged(_ entry: SleepEntry?) -> Bool {
        entry?.bedMinutes != nil || entry?.wakeMinutes != nil
    }

    /// "10:42pm", "6:58am" — standing alone, a time needs its half of the
    /// day. A bedtime before midnight is stored negative.
    static func clock(_ minutes: Int) -> String {
        let normalized = ((minutes % 1440) + 1440) % 1440
        return TimeFormatting.compactClock(minutesFromMidnight: normalized) + (normalized < 720 ? "am" : "pm")
    }
}

/// The times along the nights' shared axis, evening to noon.
struct NightAxisLabels: View {
    private static let labels = ["8p", "12a", "4a", "8a", "12p"]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Self.labels.indices, id: \.self) { index in
                if index > 0 { Spacer(minLength: 0) }
                Text(Self.labels[index])
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }
}

/// One night on the shared axis, as the sleep entry draws it: a cell every
/// half hour, the night's asleep cells dim — blue before three, gold after,
/// as the entry's two windows are — with the bedtime cell bright blue and the
/// waking one bright gold. With only one end logged, that end alone is lit.
struct NightTrack: View {
    let night: HomeSummary.Night

    static let slotMinutes = 30
    static var slots: Int { (SleepSummaryView.axis.end - SleepSummaryView.axis.start) / slotMinutes }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<Self.slots, id: \.self) { slot in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(color(slot))
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func color(_ slot: Int) -> Color {
        let start = SleepSummaryView.axis.start + slot * Self.slotMinutes
        let end = start + Self.slotMinutes
        let isMorning = start >= SleepEntry.morningWindow.0
        if let bed = night.bedMinutes, bed >= start, bed < end { return Theme.nightBright }
        if let wake = night.wakeMinutes, wake > start, wake <= end { return Theme.morningBright }
        if let bed = night.bedMinutes, let wake = night.wakeMinutes, start >= bed, end <= wake {
            return isMorning ? Theme.morningDim : Theme.nightDim
        }
        return Theme.cellEmpty
    }
}

/// The place last night's sleep goes until it's logged: a card unlike the
/// rows under it — tinted, edged with a dashed line, the moon in a circle —
/// so it reads as something to do rather than as one more night. Tapping it
/// opens the entry for this morning.
struct TodaySleepPrompt: View {
    let action: () -> Void

    private static let shape = RoundedRectangle(cornerRadius: Theme.cardRadius)

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: "moon.zzz")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.nightBright)
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(Theme.nightBright.opacity(0.18)))
                // One line, shrinking a little on a narrow phone rather than
                // wrapping.
                Text("How was last night's sleep?")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 8)
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.onFill)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Theme.nightBright))
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Self.shape.fill(Theme.nightBright.opacity(0.08)))
            .overlay(Self.shape.strokeBorder(Theme.nightBright.opacity(0.55),
                                             style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
            .contentShape(Self.shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add last night's sleep")
    }
}

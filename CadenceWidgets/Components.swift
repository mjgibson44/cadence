import SwiftUI
import WidgetKit

// Compiled into two places. In the extension these types are same-module and
// need no import; the render tests build the same views for macOS so every
// family can be put on disk as a PNG, and there they come from the app.
#if WIDGET_RENDER_TESTS
@testable import Cadence
#endif

// MARK: - The day as blocks

/// The app's own grid: one block per quarter hour, filled with whatever
/// covered its middle. Only worth drawing where there is room for 96 of them
/// to be more than a hairline each.
struct DayBlocks: View {
    let painter: DayPainter
    var count: Int = 96

    var body: some View {
        let width = 1440 / count
        HStack(spacing: 1) {
            ForEach(0..<count, id: \.self) { index in
                let minute = index * width + width / 2
                let fill = painter.fill(at: minute)
                RoundedRectangle(cornerRadius: 1)
                    .fill(fill?.color ?? painter.emptyFill(at: minute))
                    .opacity(fill?.opacity ?? 1)
            }
        }
    }
}

// MARK: - Habits

/// `DayView`'s habit row: the icon in the habit's colour, its name, the tick
/// box tinted to match, and the streak chip closing the row.
///
/// The box is a real `Toggle(isOn:intent:)` — the whole point of a habit
/// widget is ticking the thing without opening the app.
struct HabitRowView: View {
    let habit: HabitBrief
    let dateKey: String
    let streakColumn: CGFloat
    var nameSize: CGFloat = 11.5
    var tickSize: CGFloat = 15

    var body: some View {
        HStack(spacing: 7) {
            TypeIcon(symbol: habit.icon, size: 12)
                .foregroundStyle(habit.color)
            Text(habit.name)
                .font(.system(size: nameSize))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            Button(intent: ToggleHabitIntent(habitId: habit.id, dateKey: dateKey,
                                             completed: !habit.keptToday)) {
                HabitTick(isOn: habit.keptToday, color: habit.color, size: tickSize)
            }
            .buttonStyle(.plain)
            StreakChip(streak: habit.streak, color: habit.color, width: streakColumn)
        }
    }
}

/// The checkbox, at widget scale: `CheckBox` in the app, minus the animation a
/// widget cannot run.
struct HabitTick: View {
    let isOn: Bool
    let color: Color
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.radius)
            .fill(isOn ? color : Theme.widgetCellEmpty)
            .overlay {
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: size * 0.62, weight: .bold))
                        .foregroundStyle(Theme.onFill)
                } else {
                    RoundedRectangle(cornerRadius: Theme.radius)
                        .strokeBorder(Theme.textPrimary.opacity(0.14), lineWidth: 1.5)
                }
            }
            .frame(width: size, height: size)
    }
}

// MARK: - Small shared pieces

/// The quarter marks under a ribbon. Four evenly spaced labels and the
/// midnight at each end, so a block can be placed without counting.
struct DayAxis: View {
    var body: some View {
        HStack(spacing: 0) {
            mark("12a"); Spacer(minLength: 0)
            mark("6a");  Spacer(minLength: 0)
            mark("12p"); Spacer(minLength: 0)
            mark("6p");  Spacer(minLength: 0)
            mark("12a")
        }
    }

    private func mark(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 9))
            .foregroundStyle(Theme.textTertiary)
    }
}

/// A section label: the same quiet, tracked-out caps the cards use.
struct WidgetHeader: View {
    let title: String
    var trailing: String?

    var body: some View {
        HStack(spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .bold))
                .tracking(0.7)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let trailing {
                Text(trailing)
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
        }
    }
}

/// The type's rounded square with its icon, as the session bar draws it.
struct TypeChip: View {
    let type: TypeBrief
    var size: CGFloat = 20

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.radius)
            .fill(type.color)
            .frame(width: size, height: size)
            .overlay {
                TypeIcon(symbol: type.icon, size: size * 0.55)
                    .foregroundStyle(Theme.onFill)
            }
    }
}

/// The running session's line: type, name, and a clock that ticks itself.
struct ActiveSessionLine: View {
    let active: ActiveBrief
    let type: TypeBrief
    var chip: CGFloat = 20
    var nameSize: CGFloat = 12.5

    var body: some View {
        HStack(spacing: 7) {
            TypeChip(type: type, size: chip)
            Text(type.name)
                .font(.system(size: nameSize, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 4)
            // Rendered from the target instant, so it counts down on its own:
            // no timeline entry per second, and "+5m" costs one publish
            // rather than one every second after it.
            Text(active.targetEndDate, style: .timer)
                .font(.system(size: nameSize, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .fixedSize()
        }
    }
}

/// How far the session has got. `ProgressView(timerInterval:)` animates on its
/// own, so this is also free of the timeline.
struct ActiveProgress: View {
    let active: ActiveBrief
    let type: TypeBrief
    var height: CGFloat = 12
    var now: Date = Date()

    var body: some View {
        let overtime = active.isOvertime(at: now)
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: Theme.radius).fill(Theme.chip)
                RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(type.color)
                    .frame(width: geo.size.width * (overtime ? 1 : active.progress(at: now)))
            }
        }
        .frame(height: height)
    }
}

/// What the widgets say when there is nothing to say yet — a fresh install, or
/// one that has never been opened since the widget was added.
struct WidgetEmptyState: View {
    var message = "Open Lantern to get started"

    var body: some View {
        VStack(spacing: 8) {
            TypeIcon(symbol: "clock", size: 20)
                .foregroundStyle(Theme.textTertiary)
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    /// Every Cadence widget is the same dark card. Widgets follow the system
    /// appearance, and the app has only one — so this is fixed rather than
    /// adaptive, which keeps the twelve type colours exactly as they were
    /// tuned.
    func cadenceCard() -> some View {
        containerBackground(Theme.widgetBackground, for: .widget)
            .environment(\.colorScheme, .dark)
    }
}

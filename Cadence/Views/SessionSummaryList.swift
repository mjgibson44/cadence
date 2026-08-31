import SwiftUI

/// The three mood faces, drawn rather than taken from SF Symbols — which has
/// a smiling face but no neutral or frowning one, so a mixed set would read
/// as three unrelated icons.
struct MoodFace: View {
    let mood: SessionMood
    var size: CGFloat = 16

    var body: some View {
        Canvas { context, canvasSize in
            let edge = min(canvasSize.width, canvasSize.height)
            let line = max(1, edge * 0.075)
            let inset = line / 2
            let box = CGRect(x: inset, y: inset, width: edge - line, height: edge - line)
            let style = StrokeStyle(lineWidth: line, lineCap: .round)
            // Resolves to whatever foregroundStyle the row set on us.
            let color = GraphicsContext.Shading.foreground

            context.stroke(Path(ellipseIn: box), with: color, style: style)

            // Eyes sit on the upper third, mouth across the lower third.
            let eyeRadius = edge * 0.055
            for dx in [-0.19, 0.19] as [CGFloat] {
                let center = CGPoint(x: box.midX + dx * edge, y: box.midY - edge * 0.15)
                context.fill(
                    Path(ellipseIn: CGRect(x: center.x - eyeRadius, y: center.y - eyeRadius,
                                           width: eyeRadius * 2, height: eyeRadius * 2)),
                    with: color
                )
            }

            var mouth = Path()
            let left = CGPoint(x: box.midX - edge * 0.2, y: box.midY + edge * 0.13)
            let right = CGPoint(x: box.midX + edge * 0.2, y: box.midY + edge * 0.13)
            // Positive curve bows the control point downward (a smile); zero
            // leaves a straight line; negative bows it up into a frown.
            let control = CGPoint(x: box.midX, y: left.y + mood.mouthCurve * edge * 0.22)
            mouth.move(to: left)
            mouth.addQuadCurve(to: right, control: control)
            context.stroke(mouth, with: color, style: style)
        }
        // Canvas has no inherent size of its own.
        .frame(width: size, height: size)
    }
}

/// One finished session as a row: the span it ran for, what it was, then the
/// mood and feelings recorded for it, with any note underneath.
/// Sessions that were never reflected on still appear — the row is the
/// session log, and the reflection is what it picked up afterwards.
///
/// Nothing here is boxed. The row is a line of text at three weights — the
/// type in its own colour, the answers a step back from it, the span quieter
/// still — so a day's worth of them reads as a list rather than as rows of
/// competing coloured tiles.
struct SessionSummaryRow: View {
    let entry: SessionEntry
    let config: SessionTypeConfig?
    /// Width of the left-hand time column, sized for a start–end range.
    var timeColumnWidth: CGFloat = SummaryLayout.sessionTimeColumnWidth

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // A note happened at an instant; only a session spans one.
            Text(entry.isNote
                 ? TimeFormatting.clockLabel(minutesFromMidnight: TimeFormatting.minutesFromMidnight(of: entry.startDate))
                 : TimeFormatting.clockRange(from: entry.startDate, to: entry.endDate))
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: timeColumnWidth, alignment: .leading)

            VStack(alignment: .leading, spacing: 4) {
                FlowLayout(spacing: 12) {
                    typeLabel
                    if let mood = entry.reflection?.mood {
                        moodLabel(mood)
                    }
                    ForEach(entry.reflection?.feelings ?? [], id: \.self) { feeling in
                        answerLabel(feeling)
                    }
                    ForEach(entry.reflection?.health ?? [], id: \.self) { symptom in
                        healthLabel(symptom)
                    }
                    ForEach(entry.reflection?.food?.ingredients ?? [], id: \.self) { ingredient in
                        answerLabel(ingredient)
                    }
                }
                if let phases = foodPhases {
                    Text(phases)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let notes = entry.reflection?.trimmedNotes, !notes.isEmpty {
                    Text(notes)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    /// How the meal sat, on its own line: the ingredients above it are
    /// already a long list of grey words, and "Hungry" filed among them would
    /// read as something that was eaten.
    private var foodPhases: String? {
        guard let food = entry.reflection?.food else { return nil }
        var parts: [String] = []
        if !food.before.isEmpty { parts.append("Before: " + food.before.joined(separator: ", ")) }
        if !food.after.isEmpty { parts.append("After: " + food.after.joined(separator: ", ")) }
        return parts.isEmpty ? nil : parts.joined(separator: "   •   ")
    }

    /// A note has no type to name, but a row that opened with bare grey text
    /// would read as a session whose type failed to load. Say what it is.
    @ViewBuilder
    private var typeLabel: some View {
        if entry.isNote {
            HStack(spacing: 7) {
                Image(systemName: entry.isFood ? "fork.knife" : "square.and.pencil")
                    .font(.system(size: 13, weight: .semibold))
                // A meal that named itself says which one it was; the icon
                // already says it was food.
                Text(entry.isFood ? (entry.reflection?.food?.meal ?? "Food") : "Entry")
                    .font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(Theme.textSecondary)
        } else {
            HStack(spacing: 7) {
                TypeIcon(symbol: config?.icon ?? "clock", size: 15)
                Text(config?.name ?? entry.category.capitalized)
                    .font(.system(size: 15, weight: .semibold))
            }
            // The only colour in the row, now that it isn't carrying a fill.
            .foregroundStyle(config?.color ?? Theme.textPrimary)
        }
    }

    private func moodLabel(_ mood: SessionMood) -> some View {
        HStack(spacing: 7) {
            MoodFace(mood: mood, size: 16)
            Text(mood.label)
                .font(.system(size: 15))
        }
        .foregroundStyle(Theme.textTertiary)
    }

    private func answerLabel(_ feeling: String) -> some View {
        Text(feeling)
            .font(.system(size: 15))
            .foregroundStyle(Theme.textTertiary)
    }

    /// Health carries its icon still: without a fill to separate them, the
    /// symptoms and the feelings are otherwise the same grey word.
    private func healthLabel(_ symptom: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "cross.case.fill")
                .font(.system(size: 12, weight: .semibold))
            Text(symptom)
                .font(.system(size: 15))
        }
        .foregroundStyle(Theme.textTertiary)
    }
}

/// A day's finished sessions, earliest first — the shared body of the Day
/// page's sessions view and each Summary day's group.
struct SessionSummaryList: View {
    let entries: [SessionEntry]
    let typeStore: SessionTypeStore
    var timeColumnWidth: CGFloat = SummaryLayout.sessionTimeColumnWidth
    var spacing: CGFloat = 14
    var onSelect: ((SessionEntry) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Self.chronological(entries)) { entry in
                if let onSelect {
                    Button {
                        onSelect(entry)
                    } label: {
                        row(for: entry)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Edit session reflection")
                } else {
                    row(for: entry)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Stable chronological order by when each row *began*, which is the time
    /// its left column leads with — so the column reads straight down.
    ///
    /// Sorting by finish put a note written at 10:30 above the session that
    /// ran 9:00–11:00, because the session ended later. True, and unreadable:
    /// the times appeared to jump backwards. Ties fall back to the finish, and
    /// then to the original position, so the order stays stable.
    static func chronological(_ entries: [SessionEntry]) -> [SessionEntry] {
        entries.enumerated().sorted { left, right in
            if left.element.startDate != right.element.startDate {
                return left.element.startDate < right.element.startDate
            }
            if left.element.endDate != right.element.endDate {
                return left.element.endDate < right.element.endDate
            }
            return left.offset < right.offset
        }.map(\.element)
    }

    private func row(for entry: SessionEntry) -> some View {
        SessionSummaryRow(
            entry: entry,
            config: typeStore.displayConfig(for: entry.category),
            timeColumnWidth: timeColumnWidth
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

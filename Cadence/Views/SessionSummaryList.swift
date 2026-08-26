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

/// One finished session as a row: when it ended, what it was and how long,
/// then the mood and feelings recorded for it, with any note underneath.
/// Sessions that were never reflected on still appear — the row is the
/// session log, and the reflection is what it picked up afterwards.
struct SessionSummaryRow: View {
    let entry: SessionEntry
    let config: SessionTypeConfig?
    /// Width of the left-hand time column, matched to the grid/Summary labels.
    var timeColumnWidth: CGFloat = SummaryLayout.labelWidth

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(TimeFormatting.clockLabel(minutesFromMidnight: minutesFromMidnight))
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: timeColumnWidth, alignment: .leading)
                // Nudge the label onto the chips' text baseline; the chips
                // carry vertical padding the bare text doesn't.
                .padding(.top, 5)

            VStack(alignment: .leading, spacing: 8) {
                FlowLayout(spacing: 8) {
                    typeChip
                    if let mood = entry.reflection?.mood {
                        moodChip(mood)
                    }
                    ForEach(entry.reflection?.feelings ?? [], id: \.self) { feeling in
                        feelingChip(feeling)
                    }
                    ForEach(entry.reflection?.health ?? [], id: \.self) { symptom in
                        healthChip(symptom)
                    }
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

    private var minutesFromMidnight: Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: entry.endDate)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private var typeChip: some View {
        HStack(spacing: 8) {
            TypeIcon(symbol: config?.icon ?? "clock", size: 15)
            Text(config?.name ?? entry.category.capitalized)
                .font(.system(size: 15, weight: .semibold))
            Text(TimeFormatting.shortDuration(entry.durationSeconds))
                .font(.system(size: 15))
        }
        .foregroundStyle(Theme.onFill)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(config?.color ?? Theme.chip)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }

    private func moodChip(_ mood: SessionMood) -> some View {
        HStack(spacing: 7) {
            MoodFace(mood: mood, size: 16)
            Text(mood.label)
                .font(.system(size: 15))
        }
        .foregroundStyle(Theme.textPrimary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Theme.chip)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }

    private func feelingChip(_ feeling: String) -> some View {
        Text(feeling)
            .font(.system(size: 15))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.chip)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }

    private func healthChip(_ symptom: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "cross.case.fill")
                .font(.system(size: 12, weight: .semibold))
            Text(symptom)
                .font(.system(size: 15))
        }
        .foregroundStyle(Theme.textPrimary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Theme.chip)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }
}

/// A day's finished sessions, earliest first — the shared body of the Day
/// page's sessions view and each Summary day's group.
struct SessionSummaryList: View {
    let entries: [SessionEntry]
    let typeStore: SessionTypeStore
    var timeColumnWidth: CGFloat = SummaryLayout.labelWidth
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

    /// Stable chronological order: earliest finish first, latest finish last.
    static func chronological(_ entries: [SessionEntry]) -> [SessionEntry] {
        entries.enumerated().sorted { left, right in
            if left.element.endDate == right.element.endDate {
                return left.offset < right.offset
            }
            return left.element.endDate < right.element.endDate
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

#if os(macOS)
import SwiftUI

/// The day's end: what went into it, and a line about it if there's one to
/// write. The day is already ended by the time this shows — "Keep going"
/// undoes that, and "Done" just files the note.
struct WrapUpSheet: View {
    @Bindable var state: AppState
    @State private var note = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("That’s a day")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .scalableTitle()
                Spacer(minLength: 8)
                IconButton(symbol: "xmark", size: 20, box: 30) {
                    state.activePanel = nil
                }
                .padding(.trailing, -5)
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 20)
            .sheetContentWidth()

            Rectangle().fill(Theme.divider).frame(height: 1)

            ScrollView {
                WrapUpContent(totals: state.todaysTotals(), note: $note)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 24)
                    .sheetContentWidth()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SheetFooter(primaryLabel: "Done", cancelLabel: "Keep going",
                        onCancel: { state.resumeDay() },
                        onPrimary: {
                            state.saveDayNote(note)
                            state.activePanel = nil
                        })
        }
    }
}

/// The totals and the note — kept ScrollView-free so snapshots can render it.
struct WrapUpContent: View {
    let totals: [(config: SessionTypeConfig, minutes: Int)]
    @Binding var note: String

    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            VStack(alignment: .leading, spacing: 12) {
                Text(totals.isEmpty ? "Nothing logged today — that’s fine too." : "Today")
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.textSecondary)
                ForEach(totals, id: \.config.id) { total in
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: Theme.radius)
                            .fill(total.config.color)
                            .frame(width: 10, height: 10)
                        Text(total.config.name)
                            .font(.system(size: 16))
                            .foregroundStyle(Theme.textPrimary)
                        Spacer(minLength: 8)
                        Text(TimeFormatting.durationLabel(minutes: total.minutes))
                            .font(.system(size: 16, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Theme.textPrimary)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                Text("How was today?")
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.textSecondary)
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $note)
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.textPrimary)
                        .scrollContentBackground(.hidden)
                        .frame(height: 110)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                    if note.isEmpty {
                        Text("Optional")
                            .font(.system(size: 16))
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 14)
                            .allowsHitTesting(false)
                    }
                }
                .background(Theme.chip.opacity(0.7))
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif

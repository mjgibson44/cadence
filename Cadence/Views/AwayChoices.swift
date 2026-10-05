#if os(macOS)
import SwiftUI

/// The answers to "Away 12:04–12:51. Was that…": the likeliest types one tap
/// away, every other type under Other, or Neither. Shared by the prompt panel
/// and the session bar so the two always offer the same.
struct AwayChoices: View {
    let state: AppState
    let away: AppState.AwaySpan

    var body: some View {
        ForEach(away.typeIds, id: \.self) { typeId in
            if let config = state.sessionTypeStore.config(for: typeId) {
                ChipButton(label: config.name) { state.answerAway(typeId: typeId) }
            }
        }
        let others = state.awayOtherTypes(away)
        if !others.isEmpty {
            Menu {
                ForEach(others) { config in
                    Button(config.name) { state.answerAway(typeId: config.id) }
                }
            } label: {
                MenuChipLabel(text: "Other")
            }
            .menuChipStyle()
            .accessibilityLabel("Something else")
        }
        ChipButton(label: "Neither") { state.answerAway(typeId: nil) }
    }
}
#endif

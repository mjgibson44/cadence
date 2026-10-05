#if os(iOS)
import SwiftUI

/// The pages Home opens, each pushed with a back button to Home.
enum HomeDestination: Hashable {
    case fourteenDay, thirtyDay, allTime

    var title: String {
        switch self {
        case .fourteenDay: "14 Days"
        case .thirtyDay: "30 Days"
        case .allTime: "All Time"
        }
    }
}

/// The phone's first page: the summaries, one tap each from here.
struct HomeView: View {
    @Bindable var state: AppState

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach([HomeDestination.fourteenDay, .thirtyDay, .allTime], id: \.self) { destination in
                        NavigationLink(value: destination) {
                            HStack {
                                Text(destination.title)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                            .padding(16)
                            .background(Theme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Home")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        state.activePanel = .settings
                    } label: {
                        Image(systemName: "gearshape")
                            .foregroundStyle(Theme.textPrimary)
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .navigationDestination(for: HomeDestination.self) { destination in
                HomeDestinationView(state: state, destination: destination)
            }
        }
    }
}

/// A page Home opened.
struct HomeDestinationView: View {
    let state: AppState
    let destination: HomeDestination

    var body: some View {
        Group {
            switch destination {
            case .fourteenDay: SummaryView(state: state, kind: .fourteenDay, trailingDays: 14)
            case .thirtyDay: SummaryView(state: state, kind: .thirtyDay, trailingDays: 30)
            case .allTime: SummaryView(state: state, kind: .allTime, trailingDays: nil)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(destination.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
#endif

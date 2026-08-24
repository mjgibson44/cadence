import SwiftUI

struct RootView: View {
    @Bindable var state: AppState

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 20)

                // One header rule for every mode, so the pages stay consistent.
                Rectangle().fill(Theme.divider).frame(height: 1)

                switch state.mode {
                case .day: DayView(state: state)
                case .summary: WeekView(state: state)
                case .habit: HabitView(state: state)
                case .sleep: SleepView(state: state)
                }
            }

            // Bottom entry panels slide over the mode's bottom bar.
            switch state.activePanel {
            case .newSession:
                NewSessionSheet(state: state)
                    .transition(.move(edge: .bottom))
            case .settings, .none:
                EmptyView()
            }
        }
        .overlay {
            if state.activePanel == .settings {
                SettingsSheet(state: state)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(Theme.background)
        .animation(.easeInOut(duration: 0.2), value: panelAnimationKey)
        .frame(minWidth: Constants.UI.minWindowWidth, minHeight: Constants.UI.minWindowHeight)
        .onAppear { state.onAppear() }
        .onReceive(NotificationCenter.default.publisher(for: Constants.becameActiveNotification)) { _ in
            state.statsStore.ensureToday()
            state.calendarService.refreshNextEvent()
        }
    }

    private var panelAnimationKey: Int {
        switch state.activePanel {
        case .none: 0
        case .newSession: 1
        case .settings: 2
        }
    }

    private var header: some View {
        HStack(spacing: 18) {
            ForEach(AppMode.allCases) { mode in
                Button {
                    state.mode = mode
                } label: {
                    Text(mode.label)
                        .font(.system(size: 17, weight: .bold))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(state.mode == mode ? Theme.textPrimary : Theme.textSecondary)
                        .overlay(alignment: .bottom) {
                            if state.mode == mode {
                                Rectangle()
                                    .fill(Theme.textPrimary)
                                    .frame(height: 2)
                                    .offset(y: 6)
                            }
                        }
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 8)

            Text(Date().formatted(.dateTime.month(.abbreviated).day()))
                .font(.system(size: 15, weight: .medium))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(Theme.textSecondary)

            Button {
                state.activePanel = .settings
            } label: {
                TypeIcon(symbol: "gearshape", size: 17)
                    .foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(.plain)
        }
    }
}

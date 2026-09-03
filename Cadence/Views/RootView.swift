import SwiftUI
#if os(iOS)
import UIKit
#endif

struct RootView: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            header

            // One header rule for every mode, so the pages stay consistent.
            Rectangle().fill(Theme.divider).frame(height: 1)

            Group {
                switch state.mode {
                case .day: DayView(state: state)
                case .week: WeekView(state: state)
                case .month: MonthView(state: state)
                case .year: YearView(state: state)
                case .habit: HabitView(state: state)
                }
            }
            #if os(iOS)
            // A swipe pages the way the arrows do: left for the next period,
            // right for the last. Simultaneous, so the lists under it still
            // scroll, and acting only on a clearly sideways drag, so a scroll
            // doesn't turn the page. A phone gesture: on a Mac the arrows
            // are right there, and a mouse drag means selection. The shape
            // makes the gaps between the grid's cells part of the page, so
            // a swipe that starts on one still counts.
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: SwipeNavigation.minimumDistance)
                    .onEnded { value in
                        guard state.activePanel == nil, state.pendingReflection == nil,
                              let delta = SwipeNavigation.step(
                                  translation: value.translation,
                                  predictedEnd: value.predictedEndTranslation
                              )
                        else { return }
                        // Animated here rather than in the step itself, so
                        // the arrows and the date picker still swap the page
                        // where it stands — only a swipe slides it.
                        let stepped = withAnimation(PeriodSlide.animation) {
                            state.stepSelectedPeriod(by: delta)
                        }
                        if stepped {
                            UISelectionFeedbackGenerator().selectionChanged()
                        }
                    }
            )
            #endif

            // The bar rides under every page, running or not: the session
            // when there is one, and what to start when there isn't.
            ActiveSessionBar(state: state)
        }
        .overlay {
            // Every panel opens full screen over the page.
            switch state.activePanel {
            case .newSession:
                NewSessionSheet(state: state)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            case .habitEntry:
                HabitEntrySheet(state: state)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            case .sleepEntry:
                SleepEntrySheet(state: state)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            case .settings:
                SettingsSheet(state: state)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            case .activeSession:
                ActiveSessionScreen(state: state)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            case .search:
                SearchSheet(state: state)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            case .none:
                EmptyView()
            }
        }
        .overlay {
            // Above the panels deliberately: a session can end while one is
            // open, and the prompt is the thing that needs answering.
            if let pending = state.pendingReflection {
                SessionReflectionSheet(state: state, pending: pending)
                    // A fresh identity per session, so the answers and note
                    // from the last one don't carry over into the next.
                    .id(pending.entryId)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: state.pendingReflection?.entryId)
        .background(Theme.background)
        // Belt and braces: a child that insists on being too wide should be
        // clipped, not allowed to drag the whole layout off both edges.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        // Applied *after* the clip: inside it, the safe-area expansion was
        // clipped straight back off and the status bar stayed black.
        .background(Theme.background.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.2), value: panelAnimationKey)
        // A resizable window needs a floor; a phone screen is the size it is.
        // Forcing 420pt onto a 393pt device pushed the content off both edges.
        #if os(macOS)
        .frame(minWidth: Constants.UI.minWindowWidth, minHeight: Constants.UI.minWindowHeight)
        #endif
        .onAppear { state.onAppear() }
        .onReceive(NotificationCenter.default.publisher(for: Constants.becameActiveNotification)) { _ in
            state.statsStore.ensureToday()
            state.syncService.sync()
            state.calendarService.refreshNextEvent()
        }
    }

    private var panelAnimationKey: Int {
        switch state.activePanel {
        case .none: 0
        case .newSession: 1
        case .habitEntry: 2
        case .sleepEntry: 3
        case .settings: 4
        case .activeSession: 5
        case .search: 6
        }
    }

    /// The tab row: the periods, and at the far end the search, which is
    /// about every period at once rather than the one below. The same height
    /// as the bar under it, and its labels start on the same gutter as the
    /// date under them — the tabs carry a chip the rest of the header
    /// doesn't, so their boxes are pulled back out to put the text, not the
    /// chip, on the gutter.
    private var header: some View {
        HStack(spacing: ModeTab.gap) {
            ForEach(AppMode.tabs) { mode in
                ModeTab(label: mode.label, isSelected: state.mode == mode) {
                    state.mode = mode
                }
            }
            Spacer(minLength: 8)
            IconButton(symbol: "magnifyingglass", size: DateNavBar.iconSize, box: DateNavBar.buttonBox) {
                state.activePanel = .search
            }
            .keyboardShortcut("f", modifiers: .command)
            .help("Search")
            // The row is inset for the tabs' chips, not for a button: push
            // the box back out so its icon, like the gear under it, sits on
            // the gutter.
            .padding(.trailing, ModeTab.horizontalPadding - DateNavBar.edgeInset)
        }
        .padding(.horizontal, 20 - ModeTab.horizontalPadding)
        .frame(height: DateNavBar.height)
    }
}

/// One of the header's mode tabs: the selected mode is white on a chip, the
/// rest are quiet text, and hovering one previews that chip.
private struct ModeTab: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    static let horizontalPadding: CGFloat = 10
    /// Kept tight so the padded chips still read as ~18pt apart.
    static let gap: CGFloat = 2

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
                // Not fixedSize: on a phone four tabs are wider than the
                // screen, and refusing to shrink made the whole layout
                // overflow rather than just the header.
                .minimumScaleFactor(0.7)
                .foregroundStyle(isSelected || isHovered ? Theme.textPrimary : Theme.textSecondary)
                .padding(.horizontal, Self.horizontalPadding)
                .padding(.vertical, 7)
                .background(isSelected ? Theme.chip : (isHovered ? Theme.chipPressed.opacity(0.5) : .clear))
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

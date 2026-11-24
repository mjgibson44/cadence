#if os(macOS)
import SwiftUI

/// A trial of three ways round the Mac's window, picked in Settings so they
/// can be tried side by side in the real app: a sidebar down the left, as
/// Mac apps that also live on the phone mostly have it; the tabs in the
/// window's toolbar, as Calendar has its Day/Week/Month/Year; or the one
/// capsule along the foot the window has had until now.
enum MacNavStyle: String, CaseIterable, Identifiable {
    case sidebar, toolbar, capsule, docked

    static let key = "macNavStyle"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .sidebar: "Sidebar"
        case .toolbar: "Toolbar"
        case .capsule: "Floating"
        case .docked: "Full width"
        }
    }
}

// MARK: - A: the sidebar

/// The pages down the left: + at the top, the tabs, the pages Home's cards
/// open, then the running session in a card at the foot with Search and
/// Settings under it. A narrow window folds it to a rail of icons.
struct MacSidebar: View {
    @Bindable var state: AppState
    let isCompact: Bool

    static let width: CGFloat = 220
    static let compactWidth: CGFloat = 64

    var body: some View {
        VStack(alignment: isCompact ? .center : .leading, spacing: 2) {
            SidebarAddButton(state: state, isCompact: isCompact)
                .padding(.bottom, 12)
            ForEach(AppMode.tabs(state.preferences)) { page in
                row(page)
            }
            if !lookBack.isEmpty {
                if isCompact {
                    Rectangle().fill(Theme.divider).frame(width: 28, height: 1).padding(.vertical, 8)
                } else {
                    Text("Look back")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.leading, 10)
                        .padding(.top, 14)
                        .padding(.bottom, 4)
                }
                ForEach(lookBack) { page in
                    row(page)
                }
            }
            Spacer(minLength: 12)
            SidebarCurrent(state: state, isCompact: isCompact)
                .padding(.bottom, 8)
            SidebarRow(icon: "magnifyingglass", label: "Search", isSelected: state.utilityPage == .search,
                       isCompact: isCompact) {
                state.openUtility(.search)
            }
            SidebarRow(icon: "gearshape", label: "Settings", isSelected: state.utilityPage == .settings,
                       isCompact: isCompact) {
                state.openUtility(.settings)
            }
        }
        .padding(.horizontal, isCompact ? 8 : 10)
        .padding(.top, 12)
        .padding(.bottom, 12)
        .frame(width: isCompact ? Self.compactWidth : Self.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.white.opacity(0.035))
        .overlay(alignment: .trailing) {
            Rectangle().fill(Theme.divider).frame(width: 1)
        }
    }

    /// The pages Home's cards open, those that are switched on.
    private var lookBack: [AppMode] {
        var pages: [AppMode] = []
        if state.preferences.sleepEnabled { pages.append(.sleep) }
        if state.preferences.sessionsEnabled { pages.append(.notes) }
        pages.append(.summary)
        return pages
    }

    private func row(_ page: AppMode) -> some View {
        SidebarRow(icon: Self.icon(for: page), label: page.tabLabel,
                   isSelected: state.utilityPage == nil && state.mode == page,
                   isCompact: isCompact) {
            state.closeUtility()
            if page.isTab {
                state.showTab(page)
            } else {
                state.mode = page
            }
        }
    }

    static func icon(for page: AppMode) -> String {
        switch page {
        case .notes: "note.text"
        case .summary: "chart.bar"
        default: page.tabIcon
        }
    }
}

private struct SidebarRow: View {
    let icon: String
    let label: String
    let isSelected: Bool
    let isCompact: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .symbolVariant(isSelected ? .fill : .none)
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 22)
                    .foregroundStyle(isSelected ? Theme.accent : Theme.textSecondary)
                if !isCompact {
                    Text(label)
                        .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected || isHovered ? Theme.textPrimary : Theme.textPrimary.opacity(0.85))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, isCompact ? 0 : 10)
            .frame(width: isCompact ? 44 : nil, height: 34)
            .frame(maxWidth: isCompact ? nil : .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9)
                    .fill(isSelected ? Theme.controlHover : (isHovered ? Theme.control : .clear))
            )
            .contentShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// + as the sidebar's first row: the same menu the capsule's + opens, out to
/// the right of it. ⌘N opens it too.
private struct SidebarAddButton: View {
    let state: AppState
    let isCompact: Bool
    @State private var isOpen = false
    @State private var isHovered = false

    var body: some View {
        Button { isOpen.toggle() } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .semibold))
                    .rotationEffect(.degrees(isOpen ? 45 : 0))
                    .animation(.spring(duration: 0.32, bounce: 0.2), value: isOpen)
                if !isCompact {
                    Text("New")
                        .font(.system(size: 14, weight: .semibold))
                }
            }
            .foregroundStyle(Theme.textPrimary)
            .frame(width: isCompact ? 44 : nil, height: 36)
            .frame(maxWidth: isCompact ? nil : .infinity)
            .background(Capsule().fill(isHovered || isOpen ? Theme.controlHover : Theme.control))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("Add")
        .keyboardShortcut("n", modifiers: .command)
        .popover(isPresented: $isOpen, arrowEdge: .trailing) {
            AddMenuList(state: state, metrics: .mac) { item in
                isOpen = false
                item.action()
            }
            .frame(width: 220)
        }
    }
}

/// The running session as a card at the sidebar's foot: its ring, name and
/// clock — click for its page — and its controls under them. Or the day
/// running on another device, with Take over; or what to start next. On the
/// rail, just the ring.
private struct SidebarCurrent: View {
    let state: AppState
    let isCompact: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            content(now: context.date)
        }
    }

    @ViewBuilder private func content(now: Date) -> some View {
        if let session = state.activeSession,
           let config = state.sessionTypeStore.displayConfig(for: session.typeId) {
            active(session: session, config: config)
        } else if let session = state.remoteSession(now: now),
                  let config = state.sessionTypeStore.displayConfig(for: session.typeId) {
            elsewhere(session: session, config: config, now: now)
        } else if state.pilotOffer == nil, !state.isDayEnded,
                  let suggestion = state.suggestedNextSession() {
            upNext(suggestion)
        }
    }

    private func active(session: Session, config: SessionTypeConfig) -> some View {
        let _ = state.timerEngine.remaining
        let clock = sessionClockText(state: state, session: session)
        let ring = ProgressRing(progress: state.isInOvertime ? 1 : session.progress,
                                color: config.color, icon: config.icon)
        return Group {
            if isCompact {
                Button { state.activePanel = .activeSession } label: { ring }
                    .buttonStyle(.plain)
                    .help("\(config.name), \(clock)")
            } else {
                card {
                    Button { state.activePanel = .activeSession } label: {
                        HStack(spacing: 10) {
                            ring
                            VStack(alignment: .leading, spacing: 1) {
                                Text(config.name)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                Text(state.posturePrompt.map { "Time to \($0 == .stand ? "stand up" : "sit down")" } ?? clock)
                                    .font(.system(size: 12, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(state.isInOvertime || state.posturePrompt != nil
                                                     ? config.color : Theme.textSecondary)
                            }
                            .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    HStack(spacing: 6) {
                        ChipButton(label: "-5") { state.subtractFiveMinutes() }
                            .disabled(state.isInOvertime)
                            .opacity(state.isInOvertime ? 0.4 : 1)
                        ChipButton(label: "+5") { state.addFiveMinutes() }
                        if config.sitStandEnabled, state.sitStandManager.isActive {
                            let next = state.sitStandManager.currentPhase.next
                            ChipIconButton(symbol: next.icon, label: next == .stand ? "Stand up" : "Sit down",
                                           tint: state.posturePrompt != nil ? config.color : nil) {
                                state.acceptPostureSwitch()
                            }
                        }
                        Spacer(minLength: 0)
                        ChipIconButton(symbol: "xmark", label: "End session") { state.endSession() }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func elsewhere(session: Session, config: SessionTypeConfig, now: Date) -> some View {
        let device = state.remoteLive?.deviceKind ?? .mac
        let ring = ProgressRing(progress: ElsewhereRow.progress(of: session, at: now),
                                color: config.color, icon: config.icon)
        if isCompact {
            ring.help("\(config.name) on your \(device.name)")
        } else {
            card {
                HStack(spacing: 10) {
                    ring
                    VStack(alignment: .leading, spacing: 1) {
                        Text(config.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text("\(ElsewhereRow.clock(of: session, at: now)) · on your \(device.name)")
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                if state.canTakeOverDay(now: now) {
                    ChipButton(label: "Take over", prominent: true, tint: config.color) {
                        state.takeOverDay()
                    }
                }
            }
        }
    }

    @ViewBuilder private func upNext(_ suggestion: SessionSuggestion) -> some View {
        let config = suggestion.config
        if isCompact {
            Button { state.startSuggestedSession() } label: {
                ZStack {
                    Circle().stroke(config.color.opacity(0.35), lineWidth: 3)
                    TypeIcon(symbol: config.icon, size: 13).foregroundStyle(config.color)
                }
                .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .help("Start \(config.name) for \(TimeFormatting.durationLabel(minutes: suggestion.minutes))")
        } else {
            card {
                Text("Up next")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
                Text("\(config.name), \(TimeFormatting.durationLabel(minutes: suggestion.minutes))")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                if let reason = suggestion.reason {
                    Text(reason)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                }
                ChipButton(label: "Start", prominent: true, tint: config.color) {
                    state.startSuggestedSession()
                }
                .padding(.top, 2)
            }
        }
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) { content() }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.divider, lineWidth: 1))
    }
}

// MARK: - B: the toolbar

/// The tabs as a segmented control in the middle of the window's toolbar, and
/// on its right the running session as a pill — click for its page — and +.
struct MacToolbarNav: ViewModifier {
    @Bindable var state: AppState
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Picker("Page", selection: Binding(
                            get: { state.mode.isTab ? state.mode : .home },
                            set: { page in
                                state.closeUtility()
                                state.showTab(page)
                            }
                        )) {
                            ForEach(AppMode.tabs(state.preferences)) { page in
                                Text(page.tabLabel).tag(page)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: CGFloat(AppMode.tabs(state.preferences).count) * 76)
                    }
                    ToolbarItem(placement: .primaryAction) {
                        ToolbarCurrent(state: state)
                    }
                    ToolbarItem(placement: .primaryAction) {
                        ToolbarAddButton(state: state)
                    }
                }
                .modifier(HidesWindowTitle())
        } else {
            content
        }
    }
}

private struct HidesWindowTitle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.toolbar(removing: .title)
        } else {
            content
        }
    }
}

private struct ToolbarAddButton: View {
    let state: AppState
    @State private var isOpen = false

    var body: some View {
        Button { isOpen.toggle() } label: {
            Image(systemName: "plus")
        }
        .help("Add")
        .keyboardShortcut("n", modifiers: .command)
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            AddMenuList(state: state, metrics: .mac) { item in
                isOpen = false
                item.action()
            }
            .frame(width: 220)
        }
    }
}

/// The session in the toolbar: a small ring, its name and clock. Or the one
/// on another device, or what to start next with its Start.
private struct ToolbarCurrent: View {
    let state: AppState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            content(now: context.date)
        }
    }

    @ViewBuilder private func content(now: Date) -> some View {
        if let session = state.activeSession,
           let config = state.sessionTypeStore.displayConfig(for: session.typeId) {
            let _ = state.timerEngine.remaining
            Button { state.activePanel = .activeSession } label: {
                pill(ring: ProgressRing(progress: state.isInOvertime ? 1 : session.progress,
                                        color: config.color, icon: config.icon, size: 22),
                     title: config.name,
                     detail: state.posturePrompt.map { $0 == .stand ? "Stand up" : "Sit down" }
                        ?? sessionClockText(state: state, session: session),
                     detailColor: state.isInOvertime || state.posturePrompt != nil ? config.color : Theme.textSecondary)
            }
            .help("Open the session")
        } else if let session = state.remoteSession(now: now),
                  let config = state.sessionTypeStore.displayConfig(for: session.typeId) {
            let device = state.remoteLive?.deviceKind ?? .mac
            HStack(spacing: 6) {
                pill(ring: ProgressRing(progress: ElsewhereRow.progress(of: session, at: now),
                                        color: config.color, icon: config.icon, size: 22),
                     title: config.name,
                     detail: "\(ElsewhereRow.clock(of: session, at: now)) · \(device.name)",
                     detailColor: Theme.textSecondary)
                if state.canTakeOverDay(now: now) {
                    Button("Take over") { state.takeOverDay() }
                }
            }
        } else if state.pilotOffer == nil, !state.isDayEnded,
                  let suggestion = state.suggestedNextSession() {
            let config = suggestion.config
            Button { state.startSuggestedSession() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "play.fill").foregroundStyle(config.color)
                    Text("\(config.name), \(TimeFormatting.durationLabel(minutes: suggestion.minutes))")
                }
                .padding(.horizontal, 4)
            }
            .help(suggestion.reason ?? "Start what's up next")
        }
    }

    private func pill(ring: ProgressRing, title: String, detail: String, detailColor: Color) -> some View {
        HStack(spacing: 8) {
            ring
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text(detail)
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(detailColor)
        }
        .lineLimit(1)
        .padding(.horizontal, 4)
    }
}

// MARK: - Picking one

/// The trial's switch, at the top of the Mac's Settings.
struct MacNavStylePicker: View {
    @AppStorage(MacNavStyle.key) private var style: MacNavStyle = .sidebar

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionTitle(
                title: "Navigation (trial)",
                detail: "Where the pages and the running session sit in this window. Temporary, while we pick one."
            )
            SettingsGroup {
                Picker("Navigation", selection: $style) {
                    ForEach(MacNavStyle.allCases) { style in
                        Text(style.label).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 360)
            }
        }
    }
}
#endif

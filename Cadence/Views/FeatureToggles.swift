import SwiftUI

/// The parts of Lantern that can be switched off, in the order onboarding
/// introduces them. Each is drawn the way the + menu draws it, so the icon
/// you meet here is the one you'll add it with.
enum LanternFeature: String, CaseIterable, Identifiable {
    case sessions
    case planner
    case sleep
    case habits

    var id: String { rawValue }

    /// The parts this platform has. Only the Mac plans the day, so the
    /// phone never offers to switch the planner on.
    static var available: [LanternFeature] {
        #if os(macOS)
        allCases
        #else
        allCases.filter { $0 != .planner }
        #endif
    }

    var name: String {
        switch self {
        case .sessions: "Sessions"
        case .planner: "Day planner"
        case .sleep: "Sleep"
        case .habits: "Habits"
        }
    }

    var icon: String {
        switch self {
        case .sessions: "cursorarrow"
        case .planner: "sunrise"
        case .sleep: "moon"
        case .habits: "face.smiling"
        }
    }

    var color: Color {
        switch self {
        case .sessions, .planner: Theme.accent
        case .sleep: Theme.nightBright
        case .habits: Theme.typePurple
        }
    }

    var detail: String {
        switch self {
        case .sessions:
            "Time what you’re doing in blocks — focus, meetings, breaks. Lantern "
                + "suggests what’s next, and each one lands on your day."
        case .planner:
            "Each morning Lantern plans the day from your calendar and your ideal "
                + "day, and lets you know before it’s time for the next thing."
        case .sleep:
            "Log when you went to bed and when you woke. Your nights show on each "
                + "day, and add up across the weeks."
        case .habits:
            "The things you want to do every day, ticked off as you go, each with "
                + "its streak."
        }
    }

    /// One line on what the part is, for the first run's introduction.
    var summary: String {
        switch self {
        case .sessions: "Time your focus, meetings and breaks."
        case .planner: "A plan for each day, made around your calendar."
        case .sleep: "Log your nights and watch them add up."
        case .habits: "Tick off daily habits and keep your streaks."
        }
    }

    /// Why a switch can't be flipped right now, or nil when it can.
    func unavailableReason(_ preferences: PreferencesStore) -> String? {
        self == .planner && !preferences.sessionsEnabled
            ? "The plan is made of sessions, so it needs Sessions on."
            : nil
    }

    func isOn(_ preferences: PreferencesStore) -> Bool {
        switch self {
        case .sessions: preferences.sessionsEnabled
        case .planner: preferences.plansDay
        case .sleep: preferences.sleepEnabled
        case .habits: preferences.habitsEnabled
        }
    }

    /// The planner is the autopilot's level rather than a switch of its own:
    /// on brings back whatever level was last chosen, or the default if it
    /// was Off.
    func set(_ isOn: Bool, in preferences: PreferencesStore) {
        switch self {
        case .sessions: preferences.sessionsEnabled = isOn
        case .planner:
            if !isOn {
                preferences.autopilotLevel = .off
            } else if preferences.autopilotLevel == .off {
                preferences.autopilotLevel = PreferencesStore.Default.autopilotLevel
            }
        case .sleep: preferences.sleepEnabled = isOn
        case .habits: preferences.habitsEnabled = isOn
        }
    }
}

/// Every part of Lantern with what it does and a switch — the first step of
/// setup, and the top of Settings' General tab. A part switched off is hidden
/// wherever it shows, and what it had logged is kept for when it's back.
struct FeatureToggles: View {
    let preferences: PreferencesStore
    /// Onboarding's larger type; Settings keeps to its own.
    var isProminent = false

    var body: some View {
        VStack(alignment: .leading, spacing: isProminent ? 22 : 18) {
            ForEach(LanternFeature.available) { feature in
                row(feature)
            }
        }
    }

    private func row(_ feature: LanternFeature) -> some View {
        let reason = feature.unavailableReason(preferences)
        let isOn = Binding(
            get: { feature.isOn(preferences) },
            set: { feature.set($0, in: preferences) }
        )
        let box: CGFloat = isProminent ? 36 : 30
        return HStack(alignment: .top, spacing: 14) {
            TypeIcon(symbol: feature.icon, size: isProminent ? 18 : 16)
                .foregroundStyle(feature.color)
                .frame(width: box, height: box)
                .background(RoundedRectangle(cornerRadius: Theme.radius)
                    .fill(feature.color.opacity(0.16)))
            VStack(alignment: .leading, spacing: 4) {
                Text(feature.name)
                    .font(isProminent ? .system(size: 18, weight: .semibold) : SettingsFont.heading)
                    .foregroundStyle(Theme.textPrimary)
                Text(reason ?? feature.detail)
                    .font(isProminent ? .system(size: 15) : SettingsFont.detail)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            CheckBox(isOn: isOn, tint: feature.color)
                .padding(.top, (box - 26) / 2)
        }
        // The whole row is the switch, not only the box at its end.
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.15)) { isOn.wrappedValue.toggle() }
        }
        .opacity(reason == nil ? 1 : 0.45)
        .allowsHitTesting(reason == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(feature.name)
        .accessibilityValue(isOn.wrappedValue ? "On" : "Off")
        .accessibilityHint(reason ?? feature.detail)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { isOn.wrappedValue.toggle() }
    }
}

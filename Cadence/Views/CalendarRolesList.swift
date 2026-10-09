import EventKit
import SwiftUI

/// Every calendar with the role it plays. Shared by Settings and the first-run
/// flow, so the choice looks the same wherever it's made. Each row arrives
/// with its guessed role already set, so the list is a thing to glance over
/// and correct rather than fill in.
struct CalendarRolesList: View {
    @Bindable var state: AppState

    var body: some View {
        let calendars = state.calendarService.availableCalendars()
        let shared = Self.sharedTitles(calendars.map(\.title))
        VStack(alignment: .leading, spacing: 14) {
            ForEach(calendars, id: \.calendarIdentifier) { calendar in
                row(calendar, showsAccount: shared.contains(calendar.title))
            }
        }
    }

    /// The names more than one calendar goes by — the only rows that need
    /// their account under them to be told apart.
    static func sharedTitles(_ titles: [String]) -> Set<String> {
        var seen = Set<String>()
        var shared = Set<String>()
        for title in titles where !seen.insert(title).inserted {
            shared.insert(title)
        }
        return shared
    }

    private func row(_ calendar: EKCalendar, showsAccount: Bool) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: Theme.radius)
                .fill(Color(cgColor: calendar.cgColor))
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 3) {
                Text(calendar.title)
                    .font(SettingsFont.label)
                    .foregroundStyle(Theme.textPrimary)
                // Two accounts often both have a calendar called "Calendar";
                // a name that's unique needs nothing under it.
                if showsAccount, let account = calendar.source?.title, !account.isEmpty {
                    Text(account)
                        .font(SettingsFont.detail)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer(minLength: 8)
            CalendarRolePicker(role: state.calendarService.role(for: calendar)) { role in
                state.calendarService.setRole(role, for: calendar)
            }
        }
    }
}

/// The role as a chip that opens a menu of the four.
struct CalendarRolePicker: View {
    let role: CalendarRole
    let onPick: (CalendarRole) -> Void

    var body: some View {
        Menu {
            ForEach(CalendarRole.allCases) { option in
                Button {
                    onPick(option)
                } label: {
                    if option == role {
                        Label(option.label, systemImage: "checkmark")
                    } else {
                        Text(option.label)
                    }
                }
            }
        } label: {
            MenuChipLabel(text: role.label, isDimmed: role == .ignore)
        }
        .menuChipStyle()
        .accessibilityLabel("Calendar role")
        .accessibilityValue(role.label)
    }
}

extension CalendarRole {
    /// What each role does, in the words the list's explanation uses.
    static let explanation = "Work events count as meetings, Personal ones as "
        + "places you go, and Shared ones only when you’re invited."
}

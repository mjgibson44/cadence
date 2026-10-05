import EventKit
import SwiftUI

/// Every calendar with the role it plays. Shared by Settings and the first-run
/// flow, so the choice looks the same wherever it's made. Each row arrives
/// with its guessed role already set, so the list is a thing to glance over
/// and correct rather than fill in.
struct CalendarRolesList: View {
    @Bindable var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(state.calendarService.availableCalendars(), id: \.calendarIdentifier) { calendar in
                row(calendar)
            }
        }
    }

    private func row(_ calendar: EKCalendar) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: Theme.radius)
                .fill(Color(cgColor: calendar.cgColor))
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 3) {
                Text(calendar.title)
                    .font(SettingsFont.label)
                    .foregroundStyle(Theme.textPrimary)
                // Two accounts often both have a calendar called "Calendar".
                if let account = calendar.source?.title, !account.isEmpty {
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

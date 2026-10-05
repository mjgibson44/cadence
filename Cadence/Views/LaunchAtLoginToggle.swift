#if os(macOS)
import ServiceManagement
import SwiftUI

/// "Open Cadence at login", straight onto the system's own login item — there
/// is no copy of the setting to drift from it. Cadence can only notice the
/// start of a day, or anything else about it, while it's running.
///
/// macOS may hold a new login item for approval; the row says so and offers
/// the way to Login Items rather than showing a switch that won't stay on.
struct LaunchAtLoginToggle: View {
    @State private var status = SMAppService.mainApp.status
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingToggle(
                label: "Open Cadence at login",
                detail: "So it's already running when your day starts.",
                isOn: Binding(get: { status == .enabled || status == .requiresApproval },
                              set: set)
            )
            if status == .requiresApproval {
                HStack(spacing: 10) {
                    Text("macOS is waiting for you to allow it in Login Items.")
                        .font(SettingsFont.detail)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    ChipButton(label: "Open Login Items") {
                        SMAppService.openSystemSettingsLoginItems()
                    }
                }
            }
            if let failure {
                Text(failure)
                    .font(SettingsFont.detail)
                    .foregroundStyle(Theme.statusWarn)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { status = SMAppService.mainApp.status }
    }

    private func set(_ isOn: Bool) {
        do {
            if isOn {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            failure = nil
        } catch {
            failure = "Couldn't change the login item: \(error.localizedDescription)"
        }
        status = SMAppService.mainApp.status
    }
}
#endif

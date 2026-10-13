import Foundation
#if os(iOS)
import UIKit
#endif

/// Which kind of device something happened on — enough to say "on your
/// iPhone" without asking the system for the device's own name, which the
/// phone no longer gives out.
enum DeviceKind: String, Codable, Equatable {
    case mac, phone, pad

    static var current: DeviceKind {
        #if os(macOS)
        return .mac
        #else
        return UIDevice.current.userInterfaceIdiom == .pad ? .pad : .phone
        #endif
    }

    var name: String {
        switch self {
        case .mac: "Mac"
        case .phone: "iPhone"
        case .pad: "iPad"
        }
    }
}

/// This install, told apart from the user's other devices: a random id made
/// on first use and kept locally. Never synced — it's what the live day's
/// controller is compared against, so two devices must never share one.
enum DeviceIdentity {
    private static let key = "cadence.deviceId"

    static let id: String = {
        if let stored = UserDefaults.standard.string(forKey: key) { return stored }
        let made = UUID().uuidString
        UserDefaults.standard.set(made, forKey: key)
        return made
    }()
}

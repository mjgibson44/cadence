import SwiftUI

enum SessionMode: String, Codable, CaseIterable {
    case focus
    case `break`

    var label: String {
        switch self {
        case .focus: "Focus"
        case .break: "Break"
        }
    }
}

/// Kept as minimal skeleton for decoding old persisted session log entries only.
enum SessionCategory: String, Codable, CaseIterable {
    case focus, meeting, music, active, stretch, relax
}

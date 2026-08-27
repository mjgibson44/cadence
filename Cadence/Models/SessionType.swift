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

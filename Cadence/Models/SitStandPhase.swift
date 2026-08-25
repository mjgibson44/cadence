import Foundation

enum PosturePhase: String, Codable {
    case sit
    case stand

    var label: String {
        switch self {
        case .sit: "Sitting"
        case .stand: "Standing"
        }
    }

    var icon: String {
        switch self {
        case .sit: "chair.fill"
        case .stand: "figure.stand"
        }
    }

    var next: PosturePhase {
        switch self {
        case .sit: .stand
        case .stand: .sit
        }
    }
}

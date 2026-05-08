import Foundation

enum PosturePhase: String {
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

struct SitStandConfig {
    let totalDuration: TimeInterval

    var sitDuration: TimeInterval {
        Constants.SitStand.sitDuration
    }

    var standDuration: TimeInterval {
        Constants.SitStand.standDuration
    }

    func phaseDuration(for phase: PosturePhase) -> TimeInterval {
        switch phase {
        case .sit: sitDuration
        case .stand: standDuration
        }
    }

    var isEnabled: Bool {
        totalDuration >= Constants.Duration.minimumSitStandSession
    }
}

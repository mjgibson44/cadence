import SwiftUI

enum NamedColor: String, Codable, CaseIterable {
    case blue, green, purple, orange, red, pink, cyan, teal, indigo, mint, brown, yellow

    var color: Color {
        switch self {
        case .blue: Theme.typeBlue
        case .green: Theme.typeGreen
        case .purple: Theme.typePurple
        case .orange: Theme.typeGold
        case .red: Theme.typeRed
        case .yellow: Theme.typeYellow
        case .pink: .pink
        case .cyan: .cyan
        case .teal: .teal
        case .indigo: .indigo
        case .mint: .mint
        case .brown: .brown
        }
    }
}

struct SessionTypeConfig: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var icon: String
    var colorName: NamedColor
    var mode: SessionMode
    var sitStandEnabled: Bool
    var dailyGoalMinutes: Int
    var musicEnabled: Bool
    var musicPlaylist: String
    var sortOrder: Int

    var color: Color { colorName.color }

    init(id: String, name: String, icon: String, colorName: NamedColor, mode: SessionMode, sitStandEnabled: Bool = false, dailyGoalMinutes: Int = 0, musicEnabled: Bool = false, musicPlaylist: String = "", sortOrder: Int) {
        self.id = id
        self.name = name
        self.icon = icon
        self.colorName = colorName
        self.mode = mode
        self.sitStandEnabled = sitStandEnabled
        self.dailyGoalMinutes = dailyGoalMinutes
        self.musicEnabled = musicEnabled
        self.musicPlaylist = musicPlaylist
        self.sortOrder = sortOrder
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        icon = try container.decode(String.self, forKey: .icon)
        colorName = try container.decode(NamedColor.self, forKey: .colorName)
        mode = try container.decode(SessionMode.self, forKey: .mode)
        sitStandEnabled = try container.decodeIfPresent(Bool.self, forKey: .sitStandEnabled) ?? (mode == .focus)
        let defaultGoal: Int
        switch id {
        case "focus": defaultGoal = 300
        case "move": defaultGoal = 30
        case "break", "needs": defaultGoal = 15
        default: defaultGoal = 0
        }
        dailyGoalMinutes = try container.decodeIfPresent(Int.self, forKey: .dailyGoalMinutes) ?? defaultGoal
        musicEnabled = try container.decodeIfPresent(Bool.self, forKey: .musicEnabled) ?? false
        musicPlaylist = try container.decodeIfPresent(String.self, forKey: .musicPlaylist) ?? ""
        sortOrder = try container.decode(Int.self, forKey: .sortOrder)
    }

    static let defaultTypes: [SessionTypeConfig] = [
        SessionTypeConfig(id: "focus", name: "Focus", icon: "cursorarrow", colorName: .blue, mode: .focus, sitStandEnabled: true, dailyGoalMinutes: 300, sortOrder: 0),
        SessionTypeConfig(id: "meeting", name: "Meeting", icon: "video.fill", colorName: .orange, mode: .focus, sitStandEnabled: true, dailyGoalMinutes: 0, sortOrder: 1),
        SessionTypeConfig(id: "break", name: "Break", icon: "pause.fill", colorName: .purple, mode: .break, dailyGoalMinutes: 15, sortOrder: 2),
        SessionTypeConfig(id: "move", name: "Move", icon: "bolt.fill", colorName: .red, mode: .break, dailyGoalMinutes: 30, sortOrder: 3),
        SessionTypeConfig(id: "needs", name: "Needs", icon: "face.smiling", colorName: .green, mode: .break, dailyGoalMinutes: 15, sortOrder: 4),
        SessionTypeConfig(id: "media", name: "Media", icon: "sun.max", colorName: .yellow, mode: .break, dailyGoalMinutes: 0, sortOrder: 5),
    ]

    /// Session logs recorded before the four-mode redesign use old type ids.
    /// Map them onto today's types so history still renders.
    static let legacyTypeMap: [String: String] = [
        "meeting_focus": "meeting",
        "active": "move",
        "stretch": "move",
        "relax": "needs",
        "lunch": "needs",
        "music": "media",
    ]

    static func canonicalTypeId(_ raw: String) -> String {
        legacyTypeMap[raw] ?? raw
    }
}

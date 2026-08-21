import SwiftUI

enum NamedColor: String, Codable, CaseIterable {
    case blue, green, purple, orange, red, pink, cyan, teal, indigo, mint, brown, yellow

    var color: Color {
        switch self {
        case .blue: .blue
        case .green: .green
        case .purple: .purple
        case .orange: .orange
        case .red: .red
        case .pink: .pink
        case .cyan: .cyan
        case .teal: .teal
        case .indigo: .indigo
        case .mint: .mint
        case .brown: .brown
        case .yellow: .yellow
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
        case "active": defaultGoal = 30
        case "stretch", "relax": defaultGoal = 10
        case "lunch": defaultGoal = 60
        default: defaultGoal = 0
        }
        dailyGoalMinutes = try container.decodeIfPresent(Int.self, forKey: .dailyGoalMinutes) ?? defaultGoal
        musicEnabled = try container.decodeIfPresent(Bool.self, forKey: .musicEnabled) ?? false
        musicPlaylist = try container.decodeIfPresent(String.self, forKey: .musicPlaylist) ?? ""
        sortOrder = try container.decode(Int.self, forKey: .sortOrder)
    }

    static let defaultTypes: [SessionTypeConfig] = [
        SessionTypeConfig(id: "focus", name: "Focus", icon: "cursorarrow", colorName: .blue, mode: .focus, sitStandEnabled: true, dailyGoalMinutes: 300, sortOrder: 0),
        SessionTypeConfig(id: "meeting_focus", name: "Meeting Focus", icon: "video.fill", colorName: .cyan, mode: .focus, sitStandEnabled: true, dailyGoalMinutes: 0, sortOrder: 1),
        SessionTypeConfig(id: "active", name: "Active", icon: "figure.walk", colorName: .green, mode: .break, dailyGoalMinutes: 30, sortOrder: 2),
        SessionTypeConfig(id: "stretch", name: "Stretch", icon: "figure.cooldown", colorName: .purple, mode: .break, dailyGoalMinutes: 10, sortOrder: 3),
        SessionTypeConfig(id: "relax", name: "Relax", icon: "figure.mind.and.body", colorName: .orange, mode: .break, dailyGoalMinutes: 10, sortOrder: 4),
        SessionTypeConfig(id: "lunch", name: "Lunch", icon: "fork.knife", colorName: .yellow, mode: .break, dailyGoalMinutes: 60, sortOrder: 5),
        SessionTypeConfig(id: "break", name: "Break", icon: "pause.fill", colorName: .brown, mode: .break, dailyGoalMinutes: 0, sortOrder: 6),
    ]

    /// Legacy lookup for resolving old session log entries whose type may have been deleted
    static let legacyDefaults: [String: (name: String, icon: String, color: NamedColor)] = [
        "focus": ("Focus", "cursorarrow", .blue),
        "meeting": ("Meet", "person.2", .cyan),
        "music": ("Music", "music.note", .pink),
        "active": ("Active", "figure.walk", .green),
        "stretch": ("Stretch", "figure.cooldown", .purple),
        "relax": ("Relax", "figure.mind.and.body", .orange),
        "lunch": ("Lunch", "fork.knife", .yellow),
    ]
}

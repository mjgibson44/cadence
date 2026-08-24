import SwiftUI

struct Habit: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var icon: String // SF Symbol name; rendered via the custom icon set when mapped
    var colorName: NamedColor
    var enabled: Bool
    var sortOrder: Int

    var color: Color { colorName.color }

    init(id: String = UUID().uuidString, name: String, icon: String = "face.smiling",
         colorName: NamedColor = .orange, enabled: Bool = true, sortOrder: Int) {
        self.id = id
        self.name = name
        self.icon = icon
        self.colorName = colorName
        self.enabled = enabled
        self.sortOrder = sortOrder
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        icon = try container.decodeIfPresent(String.self, forKey: .icon) ?? "face.smiling"
        // Habits saved before color support default to the accent gold.
        colorName = try container.decodeIfPresent(NamedColor.self, forKey: .colorName) ?? .orange
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        sortOrder = try container.decode(Int.self, forKey: .sortOrder)
    }
}

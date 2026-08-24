import Foundation

@Observable
final class SessionTypeStore {
    var types: [SessionTypeConfig] = [] {
        didSet { save() }
    }

    /// New key for the four-mode redesign: everyone starts from the new
    /// Focus/Meeting/Break/Move/Needs/Media set.
    private static let key = "cadence.sessionTypes.v2"

    private static let newTypeColorCycle: [NamedColor] = [.teal, .pink, .indigo, .mint, .cyan, .brown]

    init() {
        load()
    }

    // MARK: - Lookup

    func config(for id: String) -> SessionTypeConfig? {
        types.first { $0.id == id }
    }

    /// Config for a session-log typeId, following the legacy-id mapping so
    /// pre-redesign history still gets a name and color.
    func displayConfig(for id: String) -> SessionTypeConfig? {
        config(for: SessionTypeConfig.canonicalTypeId(id))
    }

    var focusTypes: [SessionTypeConfig] {
        types.filter { $0.mode == .focus }.sorted { $0.sortOrder < $1.sortOrder }
    }

    var breakTypes: [SessionTypeConfig] {
        types.filter { $0.mode == .break }.sorted { $0.sortOrder < $1.sortOrder }
    }

    var orderedTypes: [SessionTypeConfig] {
        types.sorted { $0.sortOrder < $1.sortOrder }
    }

    // MARK: - CRUD

    func addType() {
        let maxOrder = types.map(\.sortOrder).max() ?? -1
        let color = Self.newTypeColorCycle[types.count % Self.newTypeColorCycle.count]
        types.append(SessionTypeConfig(
            id: UUID().uuidString,
            name: "New Type",
            icon: "face.smiling",
            colorName: color,
            mode: .break,
            sortOrder: maxOrder + 1
        ))
    }

    func update(_ config: SessionTypeConfig) {
        guard let index = types.firstIndex(where: { $0.id == config.id }) else { return }
        types[index] = config
    }

    func delete(id: String) {
        guard types.count > 1 else { return }
        types.removeAll { $0.id == id }
    }

    // MARK: - Persistence

    private func save() {
        guard let data = try? JSONEncoder().encode(types) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode([SessionTypeConfig].self, from: data),
           !decoded.isEmpty {
            types = decoded
        } else {
            types = SessionTypeConfig.defaultTypes
        }
    }
}

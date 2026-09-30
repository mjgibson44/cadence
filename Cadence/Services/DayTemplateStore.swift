import Foundation

/// Your ideal day, one per day type. Synced: it describes you, not the
/// machine, and a plan made on the phone should match the Mac's.
@Observable
final class DayTemplateStore {

    /// Fired after any local edit so sync can publish it. Set by SyncService.
    var onChange: (() -> Void)?
    private var records: MergeableMap<DayTemplate> = [:]

    /// False in unit tests / previews so they never touch the real data.
    private let persisted: Bool

    init(persisted: Bool = true) {
        self.persisted = persisted
        if persisted { load() }
    }

    /// The template as saved, or the shipped one until it's first edited.
    func template(for dayType: DayType) -> DayTemplate {
        records[dayType.rawValue]?.resolved ?? .defaults(for: dayType)
    }

    func update(_ template: DayTemplate) {
        records[template.dayType.rawValue] = Mergeable(template)
        save()
    }

    /// Empties the store in memory as well as on disk.
    func clearAll() {
        records = [:]
        save()
    }

    // MARK: - Persistence

    private static var fileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Cadence", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("dayTemplates.json")
    }

    private struct Snapshot: Codable {
        var version: Int = 1
        var templates: MergeableMap<DayTemplate> = [:]
    }

    private func save() {
        defer { onChange?() }
        guard persisted, let data = try? JSONEncoder().encode(Snapshot(templates: records)) else { return }
        try? data.write(to: Self.fileURL, options: .atomic)
    }

    private func load() {
        guard let data = try? Data(contentsOf: Self.fileURL),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
        records = snapshot.templates
    }

    func syncPayload() -> Data? {
        try? JSONEncoder().encode(Snapshot(templates: records))
    }

    func merge(remoteData: Data) {
        guard let remote = try? JSONDecoder().decode(Snapshot.self, from: remoteData) else { return }
        records = Merge.maps(local: records, remote: remote.templates)
        save()
    }
}

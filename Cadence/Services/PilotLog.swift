import Foundation

/// Where `PilotEvent`s are kept: one JSON object per line, appended, never
/// rewritten.
///
/// A line apiece rather than one JSON array, for two reasons. Appending is a
/// write at the end of the file instead of re-encoding everything on every
/// event. And a line this build can't read — an event kind a later build
/// added, or one cut short by a crash — costs that line alone, where a single
/// bad element would fail a whole array's decode.
///
/// Deliberately not synced. The log grows every day, and sync has a 1MB
/// key-value fallback it must never crowd; each device keeps what happened on
/// it, and the Mac — the one that will do the planning — has the bulk of it.
/// It sits in Application Support with the other stores, so Reset takes it
/// too.
///
/// The phone keeps none: it doesn't plan the day, so there's nothing for it
/// to learn from.
final class PilotLog {
    /// Nil keeps events in memory only — for tests and previews.
    private let fileURL: URL?
    private var memory: [PilotEvent] = []
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }()

    #if os(macOS)
    private static let isKept = true
    #else
    private static let isKept = false
    #endif

    init(fileURL: URL? = PilotLog.defaultURL) {
        self.fileURL = fileURL
    }

    static var defaultURL: URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory,
                                                        in: .userDomainMask).first else { return nil }
        let dir = appSupport.appendingPathComponent("Cadence", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("pilot-log.jsonl")
    }

    func record(_ kind: PilotEvent.Kind, at date: Date = Date()) {
        guard Self.isKept else { return }
        let event = PilotEvent(at: date, kind: kind)
        guard let fileURL else {
            memory.append(event)
            return
        }
        guard var line = try? encoder.encode(event) else { return }
        line.append(0x0A)
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            // First event: the file doesn't exist yet.
            try? line.write(to: fileURL, options: .atomic)
        }
    }

    /// Everything recorded, oldest first, skipping any line that won't decode.
    func events() -> [PilotEvent] {
        guard let fileURL else { return memory }
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return data.split(separator: 0x0A).compactMap { line in
            try? decoder.decode(PilotEvent.self, from: Data(line))
        }
    }
}

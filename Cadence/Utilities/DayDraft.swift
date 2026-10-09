#if os(macOS)
import Foundation

/// An ideal day as it comes back from "Describe it instead…": what the model
/// read out of your sentence, before it becomes the list. Plain, so turning it
/// into a template — the part that has to be right — is ordinary code with
/// tests, and the model only ever does the reading.
struct DayDraft: Equatable {
    enum Kind: String, Equatable {
        case workout, meal, focus, rest, other
    }

    struct Item: Equatable {
        var name: String
        var kind: Kind
        /// "11:00", or empty when it follows something or ends the day.
        var time: String
        var followsPrevious: Bool
        var endsDay: Bool
        var minutes: Int
    }

    var start: String
    var end: String
    var items: [Item]
    var standingDesk: Bool
    /// What was said that none of the fields could hold.
    var unused: [String]

    /// The template this describes, on top of `base` — anything the sentence
    /// didn't mention stays as it was — and whatever couldn't be used, to be
    /// shown back rather than silently dropped.
    func applied(to base: DayTemplate,
                 typeId: (Kind) -> String?) -> (template: DayTemplate, unused: [String]) {
        var template = base
        var unused = self.unused.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if let minute = Self.minute(start) { template.startMinute = minute }
        if let minute = Self.minute(end) { template.endMinute = minute }
        template.sitStand = standingDesk

        var anchors: [DayAnchor] = []
        var usedIds = Set<String>()
        for item in items {
            let name = item.name.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, let type = typeId(item.kind) else {
                if !item.name.isEmpty { unused.append(item.name) }
                continue
            }
            // Wrapping up is when the day ends, which `end` already holds —
            // not something to plan a session for.
            if item.endsDay { continue }
            let timing: DayAnchor.Timing
            if item.followsPrevious, let previous = anchors.last {
                timing = .after(anchorId: previous.id)
            } else if let minute = Self.minute(item.time) {
                timing = .at(minute: minute)
            } else {
                unused.append("\(name) (no time given)")
                continue
            }
            var id = name.lowercased().filter { $0.isLetter || $0.isNumber }
            if id.isEmpty { id = "item" }
            while usedIds.contains(id) { id += "2" }
            usedIds.insert(id)
            anchors.append(DayAnchor(id: id, name: name, typeId: type, timing: timing,
                                     minutes: min(240, max(5, item.minutes)),
                                     flexibility: .half))
        }
        if !anchors.isEmpty { template.anchors = anchors }
        return (template, unused)
    }

    /// "8:00", "08:00", "16:30", "4:30 pm", "9am" → minutes from midnight.
    static func minute(_ text: String) -> Int? {
        var value = text.lowercased().replacingOccurrences(of: " ", with: "")
        guard !value.isEmpty else { return nil }
        var offset = 0
        if value.hasSuffix("pm") || value.hasSuffix("am") {
            let isPM = value.hasSuffix("pm")
            value.removeLast(2)
            offset = isPM ? 12 * 60 : 0
            if value.hasPrefix("12") { offset -= 12 * 60 } // 12am is midnight, 12pm is noon
        }
        let parts = value.split(separator: ":").map(String.init)
        guard let hour = Int(parts[0]), parts.count <= 2 else { return nil }
        let minute = parts.count == 2 ? Int(parts[1]) : 0
        guard let minute, (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        let total = hour * 60 + minute + offset
        return (0..<(24 * 60)).contains(total) ? total : nil
    }
}
#endif

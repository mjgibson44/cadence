import SwiftUI

/// One thing the search turned up — a logged entry, or a night's sleep —
/// described the way the Day page draws it: icon, time and name, with what
/// was written beneath. It also carries the day it belongs to, since the
/// results come from every day at once and the day is what a tap opens.
struct SearchHit: Identifiable, Equatable {
    let id: String
    /// The day the hit is filed under.
    let dayKey: String
    let day: Date
    let icon: String
    let name: String
    let color: Color
    /// A session's "9:00-10:30", a moment's "10:30". Empty for a night with
    /// no times recorded.
    let time: String
    /// What was written, exactly as the Day page lists it.
    let details: [String]
    /// When it happened, which is what the results are ordered by.
    let sortDate: Date

    /// Every line the hit shows, which is every line the search reads: what
    /// you can see is what you can find.
    var searchableLines: [String] { [name] + details }
}

/// What a search came to: the hits to show, and how many were left off the
/// end — counted rather than dropped, so the list never claims to be all of
/// them.
struct SearchResults: Equatable {
    var hits: [SearchHit]
    var hidden: Int
    /// Matches from before the free fortnight, while Lantern isn't
    /// unlocked: counted, so the list can say they're there, but not shown.
    var locked: Int = 0

    var total: Int { hits.count + hidden }

    static let empty = SearchResults(hits: [], hidden: 0)
}

/// The search over everything ever logged, kept out of the view so it can be
/// tested without rendering anything.
///
/// A query is a set of words; an entry matches when every one of them appears
/// somewhere in its text, in any case and with or without accents. Every word
/// is then highlighted wherever it appears, so a hit shows why it is one.
enum EntrySearch {
    /// Past this many hits the list stops and says how many more there were.
    static let defaultLimit = 200

    private static let compareOptions: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    /// The words the query asks for. Whitespace splits them; nothing else is
    /// read into the query.
    static func terms(in query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// True when every term appears somewhere in `lines`. Nothing matches an
    /// empty query — a blank field shows nothing rather than everything.
    static func matches(_ lines: [String], terms: [String]) -> Bool {
        guard !terms.isEmpty else { return false }
        let text = lines.joined(separator: "\n")
        return terms.allSatisfy { text.range(of: $0, options: compareOptions) != nil }
    }

    /// Everywhere any term appears in `text`, in order, with overlapping hits
    /// merged into one — two terms landing on the same word highlight it
    /// once, not twice.
    static func matchRanges(in text: String, terms: [String]) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        for term in terms where !term.isEmpty {
            var from = text.startIndex
            while from < text.endIndex,
                  let range = text.range(of: term, options: compareOptions, range: from..<text.endIndex),
                  !range.isEmpty {
                found.append(range)
                from = range.upperBound
            }
        }
        found.sort { $0.lowerBound < $1.lowerBound }

        var merged: [Range<String.Index>] = []
        for range in found {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    /// `text` with every match wearing `fill` behind it and `ink` on it. The
    /// rest carries no attributes, so it takes whatever style the Text has.
    static func highlighted(_ text: String, terms: [String], fill: Color, ink: Color) -> AttributedString {
        var result = AttributedString()
        var cursor = text.startIndex
        for range in matchRanges(in: text, terms: terms) {
            result.append(AttributedString(String(text[cursor..<range.lowerBound])))
            var hit = AttributedString(String(text[range]))
            hit[AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self] = fill
            hit[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = ink
            result.append(hit)
            cursor = range.upperBound
        }
        result.append(AttributedString(String(text[cursor...])))
        return result
    }

    // MARK: - Building hits

    /// A logged entry as the search shows it: the Day page's row for it.
    static func hit(for entry: SessionEntry, dayKey: String, day: Date, kind: EntryKind) -> SearchHit {
        let notes = entry.reflection?.trimmedNotes ?? ""
        return SearchHit(
            id: entry.id.uuidString,
            dayKey: dayKey,
            day: day,
            icon: kind.icon,
            name: kind.name,
            color: kind.color,
            time: entry.isNote
                ? TimeFormatting.compactClock(of: entry.startDate)
                : TimeFormatting.compactRange(from: entry.startDate, to: entry.endDate),
            details: notes.isEmpty ? [] : [notes],
            sortDate: entry.startDate
        )
    }

    /// A night as the search shows it. With a wake time it is the morning's
    /// Wakeup row, the same one the Day page draws; without one it reads as
    /// the night itself, at its bedtime when that was recorded.
    static func hit(for night: SleepEntry, day: Date) -> SearchHit {
        let notes = night.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let isMorning = night.wakeMinutes != nil
        let minutes = night.wakeMinutes ?? night.bedMinutes
        return SearchHit(
            id: "sleep|\(night.dateKey)",
            dayKey: night.dateKey,
            day: day,
            icon: isMorning ? "sun.max" : "moon",
            name: isMorning ? "Wakeup" : "Sleep",
            color: Theme.nightBright,
            time: minutes.map(TimeFormatting.compactClock(minutesFromMidnight:)) ?? "",
            details: notes.isEmpty ? [] : [notes],
            sortDate: day.addingTimeInterval(Double(minutes ?? 0) * 60)
        )
    }

    /// Everything that says what `query` asks for, newest first. `kind` names
    /// and colours an entry the way the Day page does, so a session type can
    /// be searched for by name.
    static func results(query: String, days: [DailyStats], sleepEntries: [String: SleepEntry],
                        kind: (SessionEntry) -> EntryKind,
                        lockedBefore: Date? = nil,
                        limit: Int = defaultLimit) -> SearchResults {
        let words = terms(in: query)
        guard !words.isEmpty else { return .empty }

        var found: [SearchHit] = []
        var locked = 0
        for stats in days {
            guard let day = DayRows.date(for: stats.date) else { continue }
            for entry in stats.sessionLog {
                let candidate = hit(for: entry, dayKey: stats.date, day: day, kind: kind(entry))
                if matches(candidate.searchableLines, terms: words) {
                    found.append(candidate)
                }
            }
        }
        for night in sleepEntries.values {
            guard let day = DayRows.date(for: night.dateKey) else { continue }
            let candidate = hit(for: night, day: day)
            if matches(candidate.searchableLines, terms: words) {
                found.append(candidate)
            }
        }

        // Newest first; a tie keeps a stable order rather than the
        // dictionary's.
        found.sort { left, right in
            left.sortDate != right.sortDate ? left.sortDate > right.sortDate : left.id < right.id
        }
        // What's locked is taken out after matching, so it's counted as
        // found — the list says it's there — without being shown.
        if let lockedBefore {
            locked = found.filter { $0.day < lockedBefore }.count
            found.removeAll { $0.day < lockedBefore }
        }
        return SearchResults(hits: Array(found.prefix(limit)),
                             hidden: max(0, found.count - limit), locked: locked)
    }
}

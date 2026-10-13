import SwiftUI

/// Every note ever written, a day at a time, newest day first: notes written
/// on their own, what was said about each session, and what was said about
/// each night. Kept out of the views so it can be tested without drawing.
enum NotesArchive {
    struct Day: Identifiable {
        let key: String
        let date: Date
        /// In the order they sit in the day, the night's first.
        let notes: [DayNote]

        var id: String { key }
    }

    /// The days with anything written on them, newest first.
    static func days(statsDays: [DailyStats], sleepEntries: [String: SleepEntry]) -> [Day] {
        let statsByKey = Dictionary(statsDays.map { ($0.date, $0) }, uniquingKeysWith: { first, _ in first })
        let keys = Set(statsByKey.keys).union(sleepEntries.keys)
        return keys.compactMap { key -> Day? in
            guard let date = DayRows.date(for: key) else { return nil }
            let night = sleepEntries[key]
            let wake = night?.wakeMinutes.map { date.addingTimeInterval(Double($0) * 60) }
            let notes = DayNote.notes(entries: statsByKey[key]?.sessionLog ?? [],
                                      sleepNotes: night?.notes, wake: wake)
            return notes.isEmpty ? nil : Day(key: key, date: date, notes: notes)
        }
        .sorted { $0.key > $1.key }
    }

    /// Every day's notes as the app holds them now. Today's log lives on
    /// `today` between saves, so it's read from there rather than from the
    /// history's copy.
    static func days(state: AppState) -> [Day] {
        let today = state.statsStore.today
        var statsDays = state.statsStore.allDays.filter { $0.date != today.date }
        statsDays.append(today)
        return days(statsDays: statsDays,
                    sleepEntries: state.preferences.sleepEnabled ? state.sleepStore.entries : [:])
    }

    /// Only the notes that say every word of `query`, in what was written or
    /// in what it was written on — a session type can be searched for by
    /// name. Days left with nothing go. An empty query keeps everything.
    static func filtered(_ days: [Day], query: String, kind: (SessionEntry) -> EntryKind) -> [Day] {
        let terms = EntrySearch.terms(in: query)
        guard !terms.isEmpty else { return days }
        return days.compactMap { day in
            let kept = day.notes.filter { note in
                EntrySearch.matches(searchableLines(note, kind: kind), terms: terms)
            }
            return kept.isEmpty ? nil : Day(key: day.key, date: day.date, notes: kept)
        }
    }

    static func searchableLines(_ note: DayNote, kind: (SessionEntry) -> EntryKind) -> [String] {
        switch note.source {
        case .sleep: ["Wakeup", "Sleep", note.text]
        case .entry(let entry): [kind(entry).name, note.text]
        }
    }
}

/// The Notes page: a search bar at the top, and under it every note ever
/// written, newest day first. A note opens to edit, as it does on the Day.
struct NotesView: View {
    let state: AppState
    @State private var query = ""
    @FocusState private var isFieldFocused: Bool

    static let maxWidth: CGFloat = 640

    var body: some View {
        #if os(iOS)
        ScrollView {
            PageHeader()
            // Under the title, scrolling away with it, rather than in the
            // bar — which keeps only its buttons.
            SearchField(text: $query, prompt: "Search notes", isFocused: $isFieldFocused)
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .frame(maxWidth: Self.maxWidth)
                .frame(maxWidth: .infinity)
            list
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Theme.background.ignoresSafeArea())
        #else
        VStack(spacing: 0) {
            SearchField(text: $query, prompt: "Search notes", isFocused: $isFieldFocused)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: Self.maxWidth)
                .frame(maxWidth: .infinity)
            Rectangle().fill(Theme.divider).frame(height: 1)
            ScrollView {
                list
            }
        }
        .background(Theme.background)
        #endif
    }

    private var list: some View {
        NotesList(state: state, query: query)
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: Self.maxWidth)
            .frame(maxWidth: .infinity)
    }
}

/// The notes themselves, under a heading a day with a rule between days —
/// kept ScrollView-free so snapshots can render them.
struct NotesList: View {
    let state: AppState
    let query: String

    var body: some View {
        let terms = EntrySearch.terms(in: query)
        let kind = { (entry: SessionEntry) in DaySummary.kind(of: entry, types: state.sessionTypeStore) }
        // Before the unlock, the days past the free window keep their notes
        // to themselves, as Search does: counted, not shown.
        let lockedBefore = state.historyLockedBefore()
        let everyDay = NotesArchive.filtered(NotesArchive.days(state: state), query: query, kind: kind)
        let days = everyDay.filter { day in lockedBefore.map { day.date >= $0 } ?? true }
        let lockedNotes = everyDay.filter { day in lockedBefore.map { day.date < $0 } ?? false }
            .reduce(0) { $0 + $1.notes.count }
        let all = NotesArchive.days(state: state)
        LazyVStack(alignment: .leading, spacing: 28) {
            if all.isEmpty {
                message("Nothing written yet. A note added with +, or written about a session or a night, lands here.")
            } else if days.isEmpty && lockedNotes == 0 {
                message("No notes match “\(query.trimmingCharacters(in: .whitespacesAndNewlines))”.")
            } else {
                if !terms.isEmpty {
                    let count = days.reduce(0) { $0 + $1.notes.count }
                    Text(count == 1 ? "1 note" : "\(count) notes")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.bottom, -12)
                }
                ForEach(days) { day in
                    VStack(alignment: .leading, spacing: 14) {
                        // A rule between one day and the next, so each
                        // day's notes read as a group.
                        if day.id != days.first?.id {
                            Rectangle()
                                .fill(Theme.divider)
                                .frame(height: 1)
                                .padding(.bottom, 14)
                        }
                        Text(Self.dayLabel(day.date))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                            .textCase(.uppercase)
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(day.notes) { note in
                                Button {
                                    NoteRow.open(note, day: day.date, state: state)
                                } label: {
                                    NoteRow(state: state, note: note, terms: terms)
                                }
                                .buttonStyle(.plain)
                                .help("Edit this note")
                            }
                        }
                    }
                }
                if let lockedBefore, lockedNotes > 0 {
                    LockedRowsNote(count: lockedNotes, noun: "note", lockedBefore: lockedBefore)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Today", "Yesterday", "Sat, Oct 3" — the year only when it isn't
    /// this one.
    static func dayLabel(_ day: Date, today: Date = Date()) -> String {
        let calendar = Calendar.current
        if calendar.isDate(day, inSameDayAs: today) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
           calendar.isDate(day, inSameDayAs: yesterday) { return "Yesterday" }
        let sameYear = calendar.component(.year, from: day) == calendar.component(.year, from: today)
        return sameYear
            ? day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
            : day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 15))
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// One note: what it was written on — its icon, name and time, as a block's
/// first line — over the note, lined up under the name. Shared by the Day's
/// Notes tab and the Notes page; each says how it opens.
struct NoteRow: View {
    let state: AppState
    let note: DayNote
    /// Words to light up, on the Notes page while it's searched.
    var terms: [String] = []

    var body: some View {
        let shown = described
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TypeIcon(symbol: shown.icon, size: 14)
                    .foregroundStyle(shown.color)
                    .frame(width: 16)
                Text(highlight(shown.name))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(shown.color)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(shown.time)
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Text(highlight(note.text))
                .font(.system(size: 15))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 16 + 8)
        }
        .contentShape(Rectangle())
    }

    private var described: (icon: String, name: String, color: Color, time: String) {
        switch note.source {
        case .sleep:
            return ("sun.max", "Wakeup", Theme.nightBright,
                    note.date.map(TimeFormatting.compactClock) ?? "")
        case .entry(let entry):
            let kind = DaySummary.kind(of: entry, types: state.sessionTypeStore)
            return (kind.icon, kind.name, kind.color,
                    entry.isNote
                        ? TimeFormatting.compactClock(of: entry.startDate)
                        : TimeFormatting.compactRange(from: entry.startDate, to: entry.endDate))
        }
    }

    private func highlight(_ text: String) -> AttributedString {
        EntrySearch.highlighted(text, terms: terms, fill: Theme.highlight, ink: Theme.textPrimary)
    }

    /// Opens what the note was written on to edit it: the night's sleep, or
    /// the entry.
    static func open(_ note: DayNote, day: Date, state: AppState) {
        switch note.source {
        case .sleep: state.openSleepEntry(for: day)
        case .entry(let entry): state.editReflection(for: entry)
        }
    }

    static func help(_ note: DayNote) -> String {
        switch note.source {
        case .sleep: "Edit this day's sleep"
        case .entry: "Edit this entry"
        }
    }
}

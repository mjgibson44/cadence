import SwiftUI

/// The search over everything ever logged. Its header and search bar stay
/// put, like Settings'; under them, every entry whose text says what was
/// typed, newest first, each drawn the way the Day page draws it with its day
/// written beside the time and the matching words highlighted. Tapping a hit
/// opens that day, so the entry can be read in context.
struct SearchSheet: View {
    let state: AppState
    /// False under a bar that already names the page and has the way back.
    var showsHeader = true
    @State private var query: String
    @FocusState private var isFieldFocused: Bool

    /// How long the phone's keyboard request waits: past the panel's 0.2s
    /// arrival, with enough slack that a slow first open still lands.
    private static let keyboardDelay: TimeInterval = 0.35

    /// `initialQuery` is for snapshots; in the app the field starts empty.
    init(state: AppState, showsHeader: Bool = true, initialQuery: String = "") {
        self.state = state
        self.showsHeader = showsHeader
        _query = State(initialValue: initialQuery)
    }

    var body: some View {
        VStack(spacing: 0) {
            if showsHeader {
                HStack {
                    Text("Search")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .scalableTitle()
                    Spacer(minLength: 8)
                    IconButton(symbol: "xmark", size: 20, box: 30) {
                        state.closeUtility()
                    }
                    // Cancels the hover box's slack so the X stays on the gutter.
                    .padding(.trailing, -5)
                }
                .padding(.horizontal, 24)
                .padding(.top, 20)
                .padding(.bottom, 20)
                .sheetContentWidth()
            }

            Rectangle().fill(Theme.divider).frame(height: 1)

            searchField
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .sheetContentWidth()

            Rectangle().fill(Theme.divider).frame(height: 1)

            ScrollView {
                SearchResultsList(state: state, query: query)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 20)
                    .sheetContentWidth()
            }
            // The keyboard covers half a phone; the first scroll of the
            // results puts it away.
            .scrollDismissesKeyboard(.immediately)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .onAppear {
            // The field isn't focusable until the panel has finished
            // arriving, so the request waits for it. A Mac needs only the
            // next runloop turn; a phone won't raise the keyboard until the
            // move transition has finished, so the request there waits out
            // the animation instead.
            #if os(iOS)
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.keyboardDelay) {
                isFieldFocused = true
            }
            #else
            DispatchQueue.main.async { isFieldFocused = true }
            #endif
        }
    }

    /// The bar the page is for.
    private var searchField: some View {
        SearchField(text: $query, prompt: "Search entries", isFocused: $isFieldFocused)
    }
}

/// A search bar: the same box the entry forms' search fields use, with a
/// clear button once there's something to clear.
struct SearchField: View {
    @Binding var text: String
    let prompt: String
    var isFocused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .foregroundStyle(Theme.textPrimary)
                .focused(isFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Clear")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Capsule().fill(Theme.control))
        .contentShape(Capsule())
    }
}

/// The hits themselves — kept ScrollView-free so snapshots can render them.
struct SearchResultsList: View {
    let state: AppState
    let query: String

    var body: some View {
        let terms = EntrySearch.terms(in: query)
        let lockedBefore = state.historyLockedBefore()
        let results = EntrySearch.results(query: query, days: days,
                                          sleepEntries: state.preferences.sleepEnabled
                                              ? state.sleepStore.entries : [:],
                                          kind: { entry in
                                              DaySummary.kind(of: entry, types: state.sessionTypeStore)
                                          },
                                          lockedBefore: lockedBefore)
        VStack(alignment: .leading, spacing: DayLayout.listRowGap) {
            if terms.isEmpty {
                note("Search everything you’ve written: your entries, your nights, session types.")
            } else if results.hits.isEmpty && results.locked == 0 {
                note("No matches for “\(query.trimmingCharacters(in: .whitespacesAndNewlines))”.")
            } else {
                if !results.hits.isEmpty {
                    Text(Self.countLabel(results))
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.bottom, 4)
                }
                ForEach(results.hits) { hit in
                    row(hit, terms: terms)
                }
                if results.hidden > 0 {
                    note("\(results.hidden) more not shown — add a word to narrow it down.")
                        .padding(.top, 8)
                }
                if let lockedBefore, results.locked > 0 {
                    LockedRowsNote(count: results.locked, noun: "match", lockedBefore: lockedBefore,
                                   plural: "matches")
                        .padding(.top, 8)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Every day's log. Today's lives on `today` between saves, so it is read
    /// from there rather than from the history's copy of it.
    private var days: [DailyStats] {
        let today = state.statsStore.today
        return state.statsStore.allDays.map { $0.date == today.date ? today : $0 }
    }

    static func countLabel(_ results: SearchResults) -> String {
        results.total == 1 ? "1 match" : "\(results.total) matches"
    }

    /// "Aug 28" — the year only when it isn't this one, the way the Day
    /// page's own title reads.
    static func dayLabel(for day: Date, today: Date = Date()) -> String {
        let calendar = Calendar.current
        let sameYear = calendar.component(.year, from: day) == calendar.component(.year, from: today)
        return sameYear
            ? day.formatted(.dateTime.month(.abbreviated).day())
            : day.formatted(.dateTime.month(.abbreviated).day().year())
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 15))
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func highlight(_ text: String, _ terms: [String]) -> AttributedString {
        EntrySearch.highlighted(text, terms: terms, fill: Theme.highlight, ink: Theme.textPrimary)
    }

    /// One hit: the Day page's row for it, with the day written before the
    /// time so the results read as a dated list. Tapping it opens that day.
    private func row(_ hit: SearchHit, terms: [String]) -> some View {
        Button {
            state.showDay(hit.day)
        } label: {
            VStack(alignment: .leading, spacing: DayLayout.detailGap) {
                HStack(spacing: DayLayout.iconGap) {
                    TypeIcon(symbol: hit.icon, size: DayLayout.iconWidth)
                        .foregroundStyle(hit.color)
                        .frame(width: DayLayout.iconWidth)
                    HStack(spacing: DaySummaryLayout.weekdayGap) {
                        Text(Self.dayLabel(for: hit.day))
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.textSecondary)
                        if !hit.time.isEmpty {
                            Text(hit.time)
                                .font(.system(size: 15))
                                .foregroundStyle(Theme.textPrimary)
                        }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 12)
                    Text(highlight(hit.name, terms))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(hit.color)
                        .lineLimit(1)
                }
                ForEach(hit.details.indices, id: \.self) { index in
                    Text(highlight(hit.details[index], terms))
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, DayLayout.iconWidth + DayLayout.iconGap)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open this day")
    }
}

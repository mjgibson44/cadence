import SwiftUI

/// The Day page: the whole history, one collapsible card per day, with today
/// open and scrolled into view. Each day's header (its date and average bar)
/// sticks to the top of the scroll area while the day's rows slide under it,
/// and scrolling back into the past surfaces a "Back to today" button.
struct DayView: View {
    @Bindable var state: AppState
    /// Whether the page is scrolled away from today (the bottom). Stored as a
    /// flip rather than a distance so scrolling doesn't re-render the page
    /// every frame.
    @State private var isAwayFromToday = false

    static let scrollSpace = "dayScroll"

    var body: some View {
        let rows = DayRows.rows(from: earliestDataDate)

        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView {
                    // Periodic so the average bar and the running session's
                    // cells creep forward without any interaction.
                    TimelineView(.periodic(from: .now, by: 15)) { context in
                        DayList(
                            state: state, rows: rows, pageWidth: geo.size.width, now: context.date,
                            viewportHeight: geo.size.height,
                            onTodayVisibilityChange: { isAwayFromToday = !$0 }
                        )
                    }
                }
                .coordinateSpace(name: Self.scrollSpace)
                .onAppear {
                    // Wait one layout turn so the target includes its rows
                    // before aligning it.
                    DispatchQueue.main.async {
                        if let today = rows.last(where: \.isToday) {
                            proxy.scrollTo(today.key, anchor: .bottom)
                        }
                    }
                }
                .overlay(alignment: .bottom) {
                    if isAwayFromToday, let today = rows.last(where: \.isToday) {
                        backToTodayButton {
                            withAnimation(.easeInOut(duration: 0.35)) {
                                proxy.scrollTo(today.key, anchor: .bottom)
                            }
                        }
                    }
                }
            }
            .frame(width: geo.size.width, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var earliestDataDate: Date? {
        let earliestSession = state.statsStore.allDays
            .filter { !$0.sessionLog.isEmpty }
            .compactMap { DayRows.date(for: $0.date) }
            .min()
        return [earliestSession, state.sleepStore.earliestDate].compactMap(\.self).min()
    }

    private func backToTodayButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text("Back to today")
                    .font(.system(size: 15, weight: .semibold))
                Image(systemName: "arrow.down")
                    .font(.system(size: 13, weight: .bold))
            }
            .foregroundStyle(Theme.onFill)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
        .padding(.bottom, 14)
        .transition(.opacity)
    }
}

/// The day cards — kept ScrollView-free so snapshots can render it.
struct DayList: View {
    let state: AppState
    let rows: [DayRow]
    let pageWidth: CGFloat
    var now: Date = Date()
    /// Snapshot renders have no scroll space to measure against.
    var stickyHeaders: Bool = true
    /// The scroll viewport's height, for judging what's on screen.
    var viewportHeight: CGFloat = 0
    /// Fires with whether any part of today's section is currently visible.
    var onTodayVisibilityChange: ((Bool) -> Void)? = nil

    var body: some View {
        let statsByDay = Dictionary(uniqueKeysWithValues: state.statsStore.allDays.map { ($0.date, $0) })
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                let stats = statsByDay[row.key]
                let isExpanded = state.isSummaryDayExpanded(row.key)
                StickyDaySection(
                    isSticky: stickyHeaders,
                    headerHeight: DaySummaryLayout.headerHeight(isExpanded: isExpanded)
                ) {
                    DaySummaryHeader(
                        date: row.date,
                        header: DaySummary.header(state: state, dayKey: row.key,
                                                  stats: stats, isToday: row.isToday, now: now),
                        pageWidth: pageWidth,
                        isToday: row.isToday,
                        isExpanded: isExpanded,
                        // Animated here, at the tap, so the header's height,
                        // the rows and the padding all move in one transaction
                        // — and the periodic TimelineView re-renders don't.
                        onToggle: {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                state.toggleSummaryDay(row.key)
                            }
                        }
                    )
                } content: {
                    DaySummaryCard(
                        state: state,
                        dayKey: row.key,
                        stats: stats,
                        isToday: row.isToday,
                        isExpanded: isExpanded,
                        pageWidth: pageWidth,
                        now: now
                    )
                    // A collapsed day is only its header, whose own edge
                    // padding spaces it evenly top and bottom. An open day
                    // repeats that same pad under its last row, so both ends
                    // of the block match.
                    .padding(.bottom, isExpanded ? DaySummaryLayout.dayEdgePad : 0)

                    Rectangle().fill(Theme.divider).frame(height: 1)
                }
                .id(row.key)
                .background {
                    if row.isToday { todayVisibilityTracker }
                }
            }
        }
    }

    /// Today's section measured against the viewport: visible when any part
    /// of it overlaps, so the "Back to today" button only appears once the
    /// whole day has scrolled off — not merely once it stops being centered.
    @ViewBuilder
    private var todayVisibilityTracker: some View {
        if let onTodayVisibilityChange, stickyHeaders {
            GeometryReader { geo in
                let isVisible = Self.isOnScreen(
                    frame: geo.frame(in: .named(DayView.scrollSpace)),
                    viewportHeight: viewportHeight
                )
                Color.clear
                    .onChange(of: isVisible, initial: true) { _, new in
                        onTodayVisibilityChange(new)
                    }
            }
        }
    }

    /// Whether a section overlaps the viewport at all — its frame is measured
    /// in the scroll space, so it sits above the top at negative y and below
    /// the bottom past `viewportHeight`. Any overlap counts as showing.
    static func isOnScreen(frame: CGRect, viewportHeight: CGFloat) -> Bool {
        frame.maxY > 0 && frame.minY < viewportHeight
    }
}

/// Gives a day's header its stuck-to-the-top behavior: the section measures
/// its frame in the scroll space and offsets the header down by however far
/// the section's top has scrolled past the viewport top, stopping at the
/// section's bottom edge so the next day's header pushes it out. Plain math
/// on an eager layout — the lazy pinned-header machinery this replaces could
/// crash AppKit during live window resizes.
private struct StickyDaySection<Header: View, Content: View>: View {
    var isSticky = true
    /// This section's header height — expanded and collapsed days differ.
    let headerHeight: CGFloat
    @ViewBuilder let header: () -> Header
    @ViewBuilder let content: () -> Content

    /// Only the section currently spanning the viewport top carries a nonzero
    /// offset, so scrolling re-renders one section, not the page.
    @State private var stickyOffset: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header()
                .offset(y: stickyOffset)
                .zIndex(1)
            content()
        }
        .background {
            if isSticky {
                GeometryReader { geo in
                    let frame = geo.frame(in: .named(DayView.scrollSpace))
                    let offset = offset(for: frame)
                    Color.clear
                        .onChange(of: offset, initial: true) { _, new in
                            stickyOffset = new
                        }
                }
            }
        }
    }

    private func offset(for frame: CGRect) -> CGFloat {
        guard frame.minY < 0 else { return 0 }
        return min(-frame.minY, max(0, frame.height - headerHeight))
    }
}

/// The reference cell size the Habit page matches its columns to, so its grid
/// reads consistently with the Day rows at any window size.
enum DayGridLayout {
    static let cellGap: CGFloat = 5
    static let groupGap: CGFloat = 15
    static let rowGap: CGFloat = 5
    static let labelWidth: CGFloat = 64
    static let labelGap: CGFloat = 14
    /// The cell size every page aims for. Row size is driven by width alone,
    /// so a shorter window scrolls instead of shrinking its rows.
    static let standardCell: CGFloat = 24

    /// The size a cell wants based on fitting 12 columns across `totalWidth`
    /// (the full view width, before the 20pt side padding).
    static func widthCell(totalWidth: CGFloat) -> CGFloat {
        (totalWidth - 40 - labelWidth - labelGap - 2 * groupGap - 9 * cellGap) / 12
    }

    /// The cell size for a page of this width: the standard size, shrunk only
    /// when the window is too narrow to fit 12 columns at it.
    static func cell(forWidth totalWidth: CGFloat) -> CGFloat {
        max(6, min(standardCell, widthCell(totalWidth: totalWidth)))
    }

    /// The reference cell size, for other pages to match their rows to.
    static func matchingCell(pageWidth: CGFloat) -> CGFloat {
        cell(forWidth: pageWidth)
    }
}

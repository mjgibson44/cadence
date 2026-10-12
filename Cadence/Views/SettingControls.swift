import SwiftUI

/// The controls the settings sections and the first-run flow share, so a
/// choice looks the same wherever you are asked to make it.

/// Settings' type scale, in one place so every section reads alike: section
/// titles at the page title's size, rows smaller, their explanations smaller
/// still.
enum SettingsFont {
    static let sectionTitle = Font.system(size: 22, weight: .bold)
    static let label = Font.system(size: 15)
    /// A row that heads the list under it.
    static let heading = Font.system(size: 16, weight: .semibold)
    static let detail = Font.system(size: 13)
    /// A paragraph explaining a section or a list.
    static let body = Font.system(size: 14)
}

/// Settings' measure: text-heavy, so it never needs to run wide, and a
/// section reads as one block with room above and below it.
enum SettingsLayout {
    static let maxWidth: CGFloat = 640
    static let gutter: CGFloat = 24
    static let sectionPadding: CGFloat = 36
    /// Between the rows of one group inside a section.
    static let rowSpacing: CGFloat = 14
    /// Between the groups of a section — wider than a row's gap, so rows that
    /// belong together read as one thing.
    static let groupSpacing: CGFloat = 34
    /// Under a section's title, before its first row.
    static let titleSpacing: CGFloat = 22
}

/// Rows that belong together inside a section, at the row spacing. A section
/// stacks these at `SettingsLayout.groupSpacing`.
struct SettingsGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsLayout.rowSpacing) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The ⓘ beside a label, holding what the label can't say on its own — so the
/// page shows the settings and the explanations wait to be asked for. A hover
/// tooltip on the Mac; on a phone, which has no hover, a tap opens it.
struct InfoTip: View {
    let text: String
    var size: CGFloat = 12
    #if os(iOS)
    @State private var isShowing = false
    #endif

    var body: some View {
        #if os(macOS)
        icon
            .help(text)
            .accessibilityLabel(text)
        #else
        Button { isShowing = true } label: {
            icon
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The slack round the tap target, given back so the icon still sits
        // by its label.
        .padding(-8)
        .accessibilityLabel("About this setting")
        .accessibilityHint(text)
        // Text only, so the compact popover's squeeze — what keeps controls
        // out of phone popovers elsewhere — has nothing to break.
        .popover(isPresented: $isShowing, arrowEdge: .top) {
            Text(text)
                .font(SettingsFont.body)
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 260, alignment: .leading)
                .padding(14)
                .presentationCompactAdaptation(.popover)
        }
        #endif
    }

    private var icon: some View {
        Image(systemName: "info.circle")
            .font(.system(size: size))
            .foregroundStyle(Theme.textTertiary)
    }
}

extension View {
    /// The Mac's hover tooltip, when there's something to say; nothing on a
    /// phone, where `InfoTip` opens on a tap instead.
    @ViewBuilder
    func hoverHelp(_ text: String?) -> some View {
        #if os(macOS)
        if let text { help(text) } else { self }
        #else
        self
        #endif
    }
}

/// A row's label, with its ⓘ when it has one. On the Mac the whole label
/// shows the tooltip, not just the icon.
struct SettingLabel: View {
    let text: String
    var help: String? = nil
    var isEnabled: Bool = true
    /// For a row that heads a list under it.
    var isHeading = false

    var body: some View {
        HStack(spacing: 6) {
            Text(text)
                .font(isHeading ? SettingsFont.heading : SettingsFont.label)
                .foregroundStyle(isEnabled ? Theme.textPrimary : Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            if let help {
                InfoTip(text: help)
            }
        }
        .hoverHelp(help)
    }
}

extension View {
    /// Caps to the settings measure, centred, inside the page's gutters.
    func settingsColumn() -> some View {
        frame(maxWidth: SettingsLayout.maxWidth, alignment: .leading)
            .padding(.horizontal, SettingsLayout.gutter)
            .frame(maxWidth: .infinity)
    }

    /// One settings section: the measure, with room above and below so where
    /// one ends and the next begins shows at a glance.
    func settingsSection() -> some View {
        padding(.vertical, SettingsLayout.sectionPadding)
            .settingsColumn()
    }
}

/// A labelled number with a minus and a plus — for the lengths (a posture
/// phase, a recommended block, how long you can go without a session) that
/// want a range rather than a handful of presets.
struct SettingStepper: View {
    let label: String
    /// The quiet line under the label, where the setting needs a sentence to
    /// explain what it changes.
    var detail: String? = nil
    /// What the setting does, behind an ⓘ rather than on the page.
    var help: String? = nil
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step: Int = 5
    /// How the number reads. Minutes by default.
    var format: (Int) -> String = { "\($0)m" }
    /// Off when the whole section is switched off, so the row greys rather
    /// than disappearing.
    var isEnabled: Bool = true

    /// Wide enough for "120m" without the buttons shuffling as the number
    /// grows.
    private static let valueWidth: CGFloat = 46

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                SettingLabel(text: label, help: help, isEnabled: isEnabled)
                if let detail {
                    Text(detail)
                        .font(SettingsFont.detail)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                stepButton("minus", up: false)
                Text(format(value))
                    .font(.system(size: 16, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(isEnabled ? Theme.textPrimary : Theme.textTertiary)
                    .frame(width: Self.valueWidth)
                stepButton("plus", up: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(format(value))
    }

    private func stepButton(_ symbol: String, up: Bool) -> some View {
        let next = neighbour(up: up)
        return Button {
            value = next
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(next == value || !isEnabled ? Theme.textTertiary : Theme.textPrimary)
                .frame(width: Theme.controlHeight, height: Theme.controlHeight)
                .background(Circle().fill(Theme.control))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(next == value || !isEnabled)
        .accessibilityLabel(up ? "Increase \(label)" : "Decrease \(label)")
    }

    /// The next value in that direction: the nearest multiple of `step` past
    /// the current one, held inside the range.
    ///
    /// Computed from `value` rather than by adding `step` to it, so a value
    /// that isn't already on the grid — a 7-minute idle delay read back from
    /// an older build — steps to 10 and to 5 rather than to 12 and 2. The
    /// bounds are allowed off the grid: a range that starts at 0 and an idle delay’s
    /// 1 minute are both reachable, and stepping off one returns to it.
    /// Internal rather than private so the off-by-one has a test.
    func neighbour(up: Bool) -> Int {
        let target = up
            ? ((value / step) + 1) * step
            : ((value - 1) / step) * step
        return min(max(target, range.lowerBound), range.upperBound)
    }
}

/// A from–to pair of clock times, as two fields on one row. Minute-of-day in,
/// minute-of-day out: the date behind each field is scratch, only its time of
/// day means anything.
struct SettingTimeRange: View {
    let label: String
    var detail: String? = nil
    var help: String? = nil
    @Binding var startMinute: Int
    @Binding var endMinute: Int
    var isEnabled: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                SettingLabel(text: label, help: help, isEnabled: isEnabled)
                if let detail {
                    Text(detail)
                        .font(SettingsFont.detail)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 10) {
                timeField("From", minute: $startMinute)
                timeField("To", minute: $endMinute)
                Spacer(minLength: 0)
            }
        }
        .opacity(isEnabled ? 1 : 0.5)
        .disabled(!isEnabled)
    }

    private func timeField(_ caption: String, minute: Binding<Int>) -> some View {
        TimeOfDayField(caption: caption, minute: minute)
            .accessibilityLabel("\(label) \(caption.lowercased())")
    }
}

/// One clock time with its label, like `SettingTimeRange` with a single end.
struct SettingTime: View {
    let label: String
    var detail: String? = nil
    var help: String? = nil
    @Binding var minute: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                SettingLabel(text: label, help: help)
                if let detail {
                    Text(detail)
                        .font(SettingsFont.detail)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            TimeOfDayField(minute: $minute)
                .accessibilityLabel(label)
        }
    }
}

/// A wall-clock time on a capsule, optionally captioned — "From 8:00".
struct TimeOfDayField: View {
    var caption: String? = nil
    @Binding var minute: Int

    var body: some View {
        HStack(spacing: 8) {
            if let caption {
                Text(caption)
                    .font(SettingsFont.body)
                    .foregroundStyle(Theme.textSecondary)
            }
            DatePicker("", selection: Binding(
                get: { TimeOfDay.date(fromMinuteOfDay: minute) },
                set: { minute = TimeOfDay.minuteOfDay(from: $0) }
            ), displayedComponents: .hourAndMinute)
                .labelsHidden()
                #if os(macOS)
                .datePickerStyle(.field)
                #else
                .datePickerStyle(.compact)
                #endif
                .frame(width: 74)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: Theme.controlHeight)
        .background(Capsule().fill(Theme.control))
    }
}

/// Minute-of-day is how the working window is stored — a wall-clock time with
/// no day attached, so it still means 8am the morning after it was set.
enum TimeOfDay {
    static func date(fromMinuteOfDay minute: Int, on day: Date = Date()) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day)
        return calendar.date(byAdding: .minute, value: minute, to: start) ?? start
    }

    static func minuteOfDay(from date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// "8:00 AM" in whatever form this locale writes it.
    static func label(minuteOfDay minute: Int) -> String {
        date(fromMinuteOfDay: minute).formatted(.dateTime.hour().minute())
    }
}

/// A checkbox row: the choice on the left, the box on the right. The shape
/// every switchable setting takes.
struct SettingToggle: View {
    let label: String
    var detail: String? = nil
    var help: String? = nil
    var isHeading = false
    @Binding var isOn: Bool
    var tint: Color = Theme.accent

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                SettingLabel(text: label, help: help, isHeading: isHeading)
                if let detail {
                    Text(detail)
                        .font(SettingsFont.detail)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            CheckBox(isOn: $isOn, tint: tint)
        }
    }
}

/// A section title on its own — the sections that have nothing to add on the
/// right use this rather than an "Add…" header with no button.
struct SettingsSectionTitle: View {
    let title: String
    var detail: String? = nil
    var help: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SettingsTitleText(title: title, help: help)
            if let detail {
                Text(detail)
                    .font(SettingsFont.body)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.bottom, SettingsLayout.titleSpacing)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A heading inside a section, over a few settings that belong together — a
/// step down from the section's own title, a step up from a row's label.
struct SettingsSubheading: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(Theme.textPrimary)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A section's name, with its ⓘ when the section has more to say.
struct SettingsTitleText: View {
    let title: String
    var help: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(SettingsFont.sectionTitle)
                .foregroundStyle(Theme.textPrimary)
                // Never shrunk: the titles are short enough for a phone,
                // and shrinking one made it look like a different kind of
                // heading from its neighbours.
                .lineLimit(1)
                .fixedSize()
            if let help {
                InfoTip(text: help, size: 14)
            }
        }
        .hoverHelp(help)
    }
}

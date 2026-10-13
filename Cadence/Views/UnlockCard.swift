import StoreKit
import SwiftUI

extension View {
    /// The page itself, or — when none of it is inside the free fortnight —
    /// the unlock card in its place. Nothing of the page is drawn under it.
    func historyLock(_ isLocked: Bool, state: AppState, alignment: Alignment = .center) -> some View {
        modifier(HistoryLock(isLocked: isLocked, state: state, alignment: alignment))
    }
}

private struct HistoryLock: ViewModifier {
    let isLocked: Bool
    let state: AppState
    let alignment: Alignment

    func body(content: Content) -> some View {
        if isLocked {
            UnlockCard(state: state)
                .padding(.horizontal, 20)
                .padding(.vertical, alignment == .top ? 32 : 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        } else {
            content
        }
    }
}

/// Where a list's locked rows — the nights or days before the free
/// fortnight — would be: one line saying how many there are and why they
/// aren't shown.
struct LockedRowsNote: View {
    let count: Int
    /// "night", "day" or "match".
    let noun: String
    let lockedBefore: Date
    /// When adding an s won't do.
    var plural: String? = nil

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(count) earlier \(count == 1 ? noun : plural ?? noun + "s") locked")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("The last \(HistoryWindow.days) days are free. Unlock Lantern to see everything before "
                     + "\(UnlockCard.dayLabel(lockedBefore)).")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.cellEmpty.opacity(0.6)))
    }
}

/// The line at the head of a page whose earlier days are locked: that it's
/// showing the last fortnight, what unlocking would add, and the button.
struct UnlockStrip: View {
    let state: AppState
    /// The window's first day — everything before it is what's locked.
    let lockedBefore: Date

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Theme.accent.opacity(0.16)))
            VStack(alignment: .leading, spacing: 2) {
                Text("Showing your last \(HistoryWindow.days) days")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(detail)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            UnlockBuyButton(state: state, style: .chip, label: "Unlock \(state.unlockStore.displayPrice)")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.accent.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.accent.opacity(0.25)))
    }

    private var detail: String {
        let first = state.firstRecordedDay.map { UnlockCard.dayLabel($0) }
        return first.map { "Unlock to see everything back to \($0)." }
            ?? "Unlock to see everything before \(UnlockCard.dayLabel(lockedBefore))."
    }
}

/// What a locked page says: that everything is still there, the last
/// fortnight is free, and the rest is one purchase away.
struct UnlockCard: View {
    let state: AppState

    var body: some View {
        let store = state.unlockStore
        VStack(spacing: 0) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 56, height: 56)
                .background(Circle().fill(Theme.accent.opacity(0.16)))
                .padding(.bottom, 16)
            Text("See further back")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .padding(.bottom, 8)
            Text(message)
                .font(.system(size: 15))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 22)
            UnlockBuyButton(state: state, style: .large)
            UnlockRestoreButton(state: state)
                .padding(.top, 10)
            Text(footnote(store))
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
            if let error = store.lastError {
                Text(error)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.statusBad)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
        }
        .padding(28)
        .frame(maxWidth: 380)
        .background(RoundedRectangle(cornerRadius: 22).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Theme.divider))
        .shadow(color: .black.opacity(0.4), radius: 30, y: 10)
    }

    private var message: String {
        let kept = state.firstRecordedDay.map { "Everything since \(Self.dayLabel($0)) is still here. " } ?? ""
        return kept + "The last \(HistoryWindow.days) days are free to look back on — unlock Lantern once to see all of it, "
            + "on your Mac and iPhone."
    }

    private func footnote(_ store: UnlockStore) -> String {
        if store.isPreviewing, store.product == nil {
            return "Preview: the App Store has nothing to sell this build, so buying only pretends — until Lantern quits."
        }
        return "One-time purchase. No subscription."
    }

    /// "June 3", with the year once it's another year's.
    static func dayLabel(_ date: Date, today: Date = Date()) -> String {
        let calendar = Calendar.current
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: today)
        return sameYear
            ? date.formatted(.dateTime.month(.wide).day())
            : date.formatted(.dateTime.month(.wide).day().year())
    }
}

/// "Unlock for $2": the card's wide accent capsule, or Settings' chip.
struct UnlockBuyButton: View {
    enum Style { case large, chip }

    let state: AppState
    let style: Style
    var label: String? = nil
    @Environment(\.purchase) private var purchase

    var body: some View {
        let store = state.unlockStore
        let text = store.isPurchasing ? "Unlocking…" : (label ?? "Unlock for \(store.displayPrice)")
        switch style {
        case .large:
            Button(action: buy) {
                Text(text)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.onFill)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(Capsule().fill(Theme.accent))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(store.isPurchasing)
        case .chip:
            ChipButton(label: text, prominent: true, action: buy)
                .disabled(store.isPurchasing)
        }
    }

    private func buy() {
        Task { await state.unlockStore.buy(with: purchase) }
    }
}

struct UnlockRestoreButton: View {
    let state: AppState
    var label = "Restore Purchase"

    var body: some View {
        Button {
            Task { await state.unlockStore.restore() }
        } label: {
            Text(label)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Settings' account of the purchase: whether everything shows and why, the
/// way to buy or restore it, and in a test build, the switch that pretends
/// to be a new customer.
struct UnlockSettingsSection: View {
    @Bindable var state: AppState

    var body: some View {
        let store = state.unlockStore
        let first = state.firstRecordedDay
        let isEarly = store.isEarly(firstRecordedDay: first)
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionTitle(title: "Lantern Unlock", detail: detail(store, isEarly: isEarly))
            SettingsGroup {
                HStack {
                    Text(status(store, isEarly: isEarly))
                        .font(SettingsFont.label)
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 8)
                    if !store.isPurchased && !store.previewPurchased {
                        // Offered to early users too: App Review runs as one,
                        // and has to be able to find the purchase.
                        UnlockBuyButton(state: state, style: .chip,
                                        label: isEarly ? "Buy — \(store.displayPrice)" : nil)
                    }
                }
                HStack {
                    Text("Bought it on another device?")
                        .font(SettingsFont.label)
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 8)
                    ChipButton(label: "Restore") {
                        Task { await store.restore() }
                    }
                }
                if let error = store.lastError {
                    Text(error)
                        .font(SettingsFont.detail)
                        .foregroundStyle(Theme.typeRed)
                }
                if store.canPreview {
                    SettingToggle(
                        label: "Preview as a new customer",
                        detail: "Test builds only. Lantern acts as if it had just been downloaded from "
                            + "the App Store: anything older than \(HistoryWindow.days) days locks, and the unlock can be "
                            + "bought through.",
                        isOn: Binding(get: { store.previewsAsNewCustomer },
                                      set: { store.previewsAsNewCustomer = $0 })
                    )
                }
            }
        }
    }

    private func status(_ store: UnlockStore, isEarly: Bool) -> String {
        if store.isPurchased || store.previewPurchased { return "Unlocked" }
        if isEarly { return "Unlocked — early access" }
        return "Last \(HistoryWindow.days) days"
    }

    private func detail(_ store: UnlockStore, isEarly: Bool) -> String {
        if store.isPurchased || store.previewPurchased {
            return "Everything you’ve logged shows, back to the first day, on all your devices. Thank you."
        }
        if isEarly {
            return "You were using Lantern before it was sold, so everything is yours already. "
                + "If you’d like to support it anyway, you can buy it below."
        }
        return "Every part of Lantern is free. The pages look back \(HistoryWindow.days) days; unlock once for "
            + "\(store.displayPrice) to see everything before that, on your Mac and iPhone. No subscription."
    }
}

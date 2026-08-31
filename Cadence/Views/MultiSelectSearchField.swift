import SwiftUI

/// Words the user has taught the search fields, kept per field so "Oatmeal"
/// learned on the food form doesn't surface as a feeling. Once added, a word
/// suggests itself forever after.
enum CustomOptions {
    private static func defaultsKey(_ field: String) -> String {
        "cadence.customOptions.\(field)"
    }

    static func options(for field: String) -> [String] {
        UserDefaults.standard.stringArray(forKey: defaultsKey(field)) ?? []
    }

    static func add(_ item: String, for field: String) {
        var list = options(for: field)
        guard !list.contains(item) else { return }
        list.append(item)
        list.sort()
        UserDefaults.standard.set(list, forKey: defaultsKey(field))
    }
}

/// A search box that builds a list instead of laying every option out: typing
/// filters the known options into tappable suggestions, return adds whatever
/// was typed, and what's been picked collects underneath as removable chips.
/// Unknown words are Capitalized to match the built-ins and — when the field
/// has a `vocabularyKey` — remembered as suggestions for next time.
struct MultiSelectSearchField: View {
    let placeholder: String
    let options: [String]
    /// Where custom entries are remembered; nil forgets them after saving.
    var vocabularyKey: String? = nil
    let tint: Color
    @Binding var selection: Set<String>

    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            field

            if !suggestions.isEmpty {
                FlowLayout(spacing: 8) {
                    ForEach(suggestions, id: \.self) { option in
                        suggestionChip(option)
                    }
                }
            }

            if !selection.isEmpty {
                FlowLayout(spacing: 8) {
                    ForEach(orderedSelection, id: \.self) { item in
                        selectedChip(item)
                    }
                }
            }
        }
    }

    /// Everything this field can suggest: the built-ins, then what the user
    /// has taught it.
    private var allOptions: [String] {
        guard let vocabularyKey else { return options }
        return options + CustomOptions.options(for: vocabularyKey).filter { !options.contains($0) }
    }

    /// Known options in their canonical order, then anything typed in.
    private var orderedSelection: [String] {
        let known = allOptions
        return known.filter { selection.contains($0) }
            + selection.subtracting(known).sorted()
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var suggestions: [String] {
        guard !trimmedQuery.isEmpty else { return [] }
        return Array(
            allOptions
                .filter { !selection.contains($0) && $0.localizedCaseInsensitiveContains(trimmedQuery) }
                .prefix(8)
        )
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            TextField(placeholder, text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .foregroundStyle(Theme.textPrimary)
                .onSubmit { addQuery() }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Theme.chip.opacity(0.7))
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
    }

    /// What return files for `typed`: the option it names in any case, or the
    /// word Capitalized The Way The Built-Ins Are.
    static func normalized(_ typed: String, options: [String]) -> String {
        if let match = options.first(where: { $0.caseInsensitiveCompare(typed) == .orderedSame }) {
            return match
        }
        return typed.capitalized
    }

    private func addQuery() {
        let typed = trimmedQuery
        guard !typed.isEmpty else { return }
        let entry = Self.normalized(typed, options: allOptions)
        selection.insert(entry)
        if let vocabularyKey, !options.contains(entry) {
            CustomOptions.add(entry, for: vocabularyKey)
        }
        query = ""
    }

    private func selectedChip(_ item: String) -> some View {
        Button {
            selection.remove(item)
        } label: {
            HStack(spacing: 7) {
                Text(item)
                    .font(.system(size: 16, weight: .semibold))
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(Theme.onFill)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(tint)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
        .help("Remove \(item)")
    }

    private func suggestionChip(_ option: String) -> some View {
        Button {
            selection.insert(option)
            query = ""
        } label: {
            Text(option)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Theme.chip)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
        }
        .buttonStyle(.plain)
    }
}

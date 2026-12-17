// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// Turns the groups of a sheet into the entries of a Character, nothing else: no reference
/// Character, no model. The profile (and the reference's entries outside any group) are the
/// Character's own entries, every other group is a section with its title.
enum CharacterSheetEntries {
    struct GroupEntries {
        let group: CharacterSheetGroup
        var entries: [CharacterImportResult.Entry]
    }

    /// The entries of every group. A name that repeats in a group gets a number (`Besonderes`,
    /// `Besonderes 2`); a pair without a label has no entry.
    static func entries(of groups: [CharacterSheetGroup]) -> [GroupEntries] {
        groups.map { group in
            var counts: [String: Int] = [:]
            var entries: [CharacterImportResult.Entry] = []
            for pair in group.pairs {
                let label = pair.label.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !label.isEmpty else { continue }
                let count = (counts[label.lowercased()] ?? 0) + 1
                counts[label.lowercased()] = count
                entries.append(entry(name: count == 1 ? label : "\(label) \(count)", value: pair.value))
            }
            return GroupEntries(group: group, entries: entries)
        }
    }

    /// The result to save: the section without a title holds the Character's own entries (the
    /// profile), then one section per other group in the given order.
    static func result(from groups: [GroupEntries], pendingDice: [CharacterImportResult.PendingDice] = []) -> CharacterImportResult {
        var sections: [CharacterImportResult.Section] = []
        var root: [CharacterImportResult.Entry] = []
        for item in groups where !item.entries.isEmpty {
            if item.group.kind == .profile || item.group.title.isEmpty {
                root += item.entries
            } else {
                sections.append(CharacterImportResult.Section(id: UUID(), title: item.group.title, entries: item.entries))
            }
        }
        if !root.isEmpty { sections.insert(CharacterImportResult.Section(id: UUID(), title: "", entries: root), at: 0) }
        return CharacterImportResult(sections: sections, pendingDice: pendingDice)
    }

    /// `value` as a plain number (`12`, `-2`, `7.5`), or `nil`. A decimal comma is accepted.
    static func normalizedNumber(_ value: String) -> String? {
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("+") { text.removeFirst() }
        text = text.replacingOccurrences(of: ",", with: ".")
        guard text.wholeMatch(of: #/-?\d+(?:\.\d+)?/#) != nil else { return nil }
        return text
    }

    /// The type an entry gets from its value: a whole number is a number, a number with decimals
    /// (a point or a comma) is a decimal, anything else is text. A plus sign is no part of the
    /// number (`+2` is 2).
    static func entry(name: String, value: String) -> CharacterImportResult.Entry {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        var kind = CharacterTemplate.ValueKind.text
        var stored = text
        if let number = normalizedNumber(text) {
            stored = number
            kind = number.contains(".") ? .decimal : .number
        }
        return CharacterImportResult.Entry(name: name, kind: kind, value: stored, diceId: nil)
    }
}

#endif

// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// Phase 4: links to table entries. An entry of a weapons, armor, skills, talents, spells or
/// equipment group whose name is the name of a table of the library gets that table's link
/// appended to its value. Only an exact name (no case, no accents) links: a guess would put a
/// wrong table on a character. No model, and the library is asked only through the provider.
enum CharacterSheetLinks {
    static let linkedKinds: Set<CharacterSheetGroupKind> = [.weapons, .armor, .skills, .talents, .spells, .equipment]
    /// Entries looked up per sheet.
    static let maximumLookups = 300

    @MainActor
    static func apply(to groups: inout [CharacterSheetEntries.GroupEntries], lookup: any CharacterImportTableLookup) async {
        var cache: [String: String?] = [:]
        var lookups = 0
        for groupIndex in groups.indices {
            let isLinked = groups[groupIndex].group.kind.map(linkedKinds.contains) ?? false
            guard isLinked else { continue }
            for entryIndex in groups[groupIndex].entries.indices {
                let entry = groups[groupIndex].entries[entryIndex]
                let name = Self.lookupName(entry.name)
                let key = CharacterSheetVocabulary.key(of: name)
                guard !key.isEmpty else { continue }
                let link: String?
                if let cached = cache[key] {
                    link = cached
                } else if lookups < maximumLookups {
                    lookups += 1
                    let links = await lookup.tableLinks(matching: name, limit: 5)
                    link = links.first { CharacterSheetVocabulary.key(of: $0.name) == key }?.markdown
                    cache[key] = link
                } else {
                    link = nil
                }
                guard let link else { continue }
                groups[groupIndex].entries[entryIndex] = CharacterImportResult.Entry(
                    name: entry.name,
                    kind: .text,
                    value: [entry.value, link].filter { !$0.isEmpty }.joined(separator: " "),
                    diceId: entry.diceId,
                    isExtra: entry.isExtra
                )
            }
        }
    }

    /// The entry's name without the number the repeats got and without a count in front
    /// (`5x Lynzblatt`).
    static func lookupName(_ name: String) -> String {
        var result = name.trimmingCharacters(in: .whitespaces)
        if let match = result.firstMatch(of: #/ \d+$/#), result.distance(from: result.startIndex, to: match.range.lowerBound) > 0 {
            result.removeSubrange(match.range)
        }
        if let match = result.prefixMatch(of: #/\d+\s*[xX×]\s*/#) { result.removeSubrange(match.range) }
        return result.trimmingCharacters(in: .whitespaces)
    }
}

#endif

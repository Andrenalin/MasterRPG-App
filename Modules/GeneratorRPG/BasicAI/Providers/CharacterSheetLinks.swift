// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// Phase 4: links to table entries. The name of an entry of a weapons, armor, skills, talents,
/// spells or equipment group that is the name of an entry of a table of the library becomes the
/// link to that table entry (`Flink` becomes `[Flink](…)`); the value stays as it is. Only an
/// exact name (no case, no accents) links: a guess would put a wrong table on a character. A
/// table that has the name itself (a spell that is a table of its own) is linked the same way.
///
/// When the name is in several tables, `CharacterSheetTableChoosing` finds the table of the
/// group: the reference Character's tables first, then the table that has the most entries of
/// the group, then tags and folders that name the group. What stays open is asked of the user
/// (`chooser`); without a chooser such a group links only the entries that one table has.
///
/// No model, and the library is asked only through the provider.
enum CharacterSheetLinks {
    static let linkedKinds: Set<CharacterSheetGroupKind> = [.weapons, .armor, .skills, .talents, .spells, .equipment]
    /// Entries looked up per sheet.
    static let maximumLookups = 300

    @MainActor
    static func apply(
        to groups: inout [CharacterSheetEntries.GroupEntries],
        lookup: any CharacterImportTableLookup,
        template: CharacterTemplate? = nil,
        chooser: CharacterTableChooser? = nil
    ) async {
        // The names to look up, once each.
        var names: [String: String] = [:]
        for item in groups where isLinked(item.group) {
            for entry in item.entries {
                let name = lookupName(entry.name)
                let key = CharacterSheetVocabulary.key(of: name)
                if !key.isEmpty, names[key] == nil, names.count < maximumLookups { names[key] = name }
            }
        }
        guard !names.isEmpty else { return }
        let found = await lookup.entryLinks(named: Array(names.values))
        let byKey = Dictionary(grouping: found) { CharacterSheetVocabulary.key(of: $0.entryName) }
        var tableNames: [String: String?] = [:]

        for groupIndex in groups.indices where isLinked(groups[groupIndex].group) {
            let group = groups[groupIndex].group
            let keys = groups[groupIndex].entries.map { CharacterSheetVocabulary.key(of: lookupName($0.name)) }
            let table = await chosenTable(for: group, keys: keys, byKey: byKey, template: template, chooser: chooser)
            if table.isSkipped { continue }

            for entryIndex in groups[groupIndex].entries.indices {
                let entry = groups[groupIndex].entries[entryIndex]
                let key = keys[entryIndex]
                guard !key.isEmpty else { continue }
                var markdown = table.links[key]?.markdown
                // Another table's entry only when no other table has the name.
                if markdown == nil, let own = byKey[key], Set(own.map(\.tableId)).count == 1 { markdown = own.first?.markdown }
                if markdown == nil {
                    if let cached = tableNames[key] {
                        markdown = cached
                    } else {
                        let links = await lookup.tableLinks(matching: names[key] ?? lookupName(entry.name), limit: 5)
                        markdown = links.first { CharacterSheetVocabulary.key(of: $0.name) == key }?.markdown
                        tableNames[key] = markdown
                    }
                }
                guard let markdown else { continue }
                groups[groupIndex].entries[entryIndex].name = markdown
            }
        }
    }

    private static func isLinked(_ group: CharacterSheetGroup) -> Bool {
        group.kind.map(linkedKinds.contains) ?? false
    }

    /// The table the entries of `group` link into: its entries by name key; or nothing (`isSkipped`
    /// when the user chose no table).
    private struct Table {
        var links: [String: CharacterTableEntryLink] = [:]
        var isSkipped = false

        init(links: [String: CharacterTableEntryLink] = [:], isSkipped: Bool = false) {
            self.links = links
            self.isSkipped = isSkipped
        }
    }

    @MainActor
    private static func chosenTable(
        for group: CharacterSheetGroup,
        keys: [String],
        byKey: [String: [CharacterTableEntryLink]],
        template: CharacterTemplate?,
        chooser: CharacterTableChooser?
    ) async -> Table {
        // The tables that have entries of the group, with the entries they have.
        var tables: [UUID: (name: String, hints: [String], links: [String: CharacterTableEntryLink])] = [:]
        for key in Set(keys) where !key.isEmpty {
            for link in byKey[key] ?? [] {
                var table = tables[link.tableId] ?? (link.tableName, link.hints, [:])
                if table.links[key] == nil { table.links[key] = link }
                tables[link.tableId] = table
            }
        }
        let candidates = tables.map {
            CharacterSheetTableChoosing.Candidate(id: $0.key, name: $0.value.name, hints: $0.value.hints, count: $0.value.links.count)
        }
        switch CharacterSheetTableChoosing.resolve(
            candidates: candidates, group: group, referenceTableIds: referenceTableIds(for: group, template: template)
        ) {
        case .none:
            return Table()
        case .table(let id):
            return Table(links: tables[id]?.links ?? [:])
        case .ask(let pool):
            guard let chooser else { return Table() }
            let choice = CharacterTableChoice(
                groupTitle: group.title,
                entryNames: Array(group.pairs.map(\.label).prefix(5)),
                candidates: pool.map { CharacterTableChoice.Candidate(id: $0.id, name: $0.name, hints: $0.hints, matchCount: $0.count) }
            )
            guard let id = await chooser(choice), let table = tables[id] else { return Table(isSkipped: true) }
            return Table(links: table.links)
        }
    }

    /// The tables the reference Character's group of this kind or title links to.
    static func referenceTableIds(for group: CharacterSheetGroup, template: CharacterTemplate?) -> Set<UUID> {
        var ids: Set<UUID> = []
        let title = CharacterSheetVocabulary.key(of: group.title)
        for section in template?.sections ?? [] where !section.title.isEmpty {
            let sectionKind = (CharacterSheetVocabulary.kind(ofTable: section.title) ?? CharacterSheetVocabulary.kind(ofLabel: section.title))?.kind
            let isSame = CharacterSheetVocabulary.key(of: section.title) == title
                || (group.kind != nil && sectionKind == group.kind)
            if isSame { ids.formUnion(section.tableIds) }
        }
        return ids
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

/// Which table of several holds the entries of a group.
enum CharacterSheetTableChoosing {
    struct Candidate: Equatable {
        let id: UUID
        let name: String
        let hints: [String]
        /// How many of the group's entries the table has.
        let count: Int
    }

    enum Outcome: Equatable {
        case none
        case table(UUID)
        /// These tables are equally likely: the user decides.
        case ask([Candidate])
    }

    /// The shortest hint that counts: `Art` in a folder name would match everything.
    static let minimumHintLength = 4

    /// 1. A table the reference Character links to for this group.
    /// 2. The tables with the most entries of the group (fewer entries lose).
    /// 3. A tag, a folder or the name that is the group's title or a common word for its kind.
    /// 4. Several left: ask.
    static func resolve(candidates: [Candidate], group: CharacterSheetGroup, referenceTableIds: Set<UUID>) -> Outcome {
        var pool = candidates
        guard !pool.isEmpty else { return .none }

        let fromReference = pool.filter { referenceTableIds.contains($0.id) }
        if !fromReference.isEmpty { pool = fromReference }

        let top = pool.map(\.count).max() ?? 0
        pool = pool.filter { $0.count == top }
        if pool.count == 1 { return .table(pool[0].id) }

        let words = groupWords(group)
        let hinted = pool.filter { candidate in
            (candidate.hints + [candidate.name]).contains { hint in matches(hint, words: words) }
        }
        if !hinted.isEmpty { pool = hinted }
        if pool.count == 1 { return .table(pool[0].id) }

        return .ask(pool.sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) })
    }

    /// The group's title and the common words of its kind in both languages, folded.
    static func groupWords(_ group: CharacterSheetGroup) -> [String] {
        var words = [group.title]
        if let kind = group.kind {
            words += [kind.title(in: .german), kind.title(in: .english)]
        }
        return Set(words.map(CharacterSheetVocabulary.key(of:)).filter { $0.count >= minimumHintLength }).sorted()
    }

    private static func matches(_ hint: String, words: [String]) -> Bool {
        let key = CharacterSheetVocabulary.key(of: hint)
        guard key.count >= minimumHintLength else { return false }
        return words.contains { $0.contains(key) || key.contains($0) }
    }
}

#endif

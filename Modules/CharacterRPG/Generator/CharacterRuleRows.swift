// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

extension CharacterRuleRun {
    /// An entry of a Table a step chooses or takes from.
    struct Row: Equatable, Sendable {
        var value: String
        /// How many faces of the die lead to it; 1 for a list.
        var weight: Int = 1
        /// The row's own name: what a point pool calls the value.
        var name = ""
        /// The limits of the value in a point pool ("4-8"); `nil` for a row without them.
        var limits: ClosedRange<Int>?
        /// The level the entry needs, or the level of a spell ("Stufe 3").
        var level: Int?
        /// How often it can be taken ("(III)"); `nil` for once.
        var maximumRank: Int?
        /// Who may take it, any one of them: "KRI 4 (III), SPÄ 1 (III)". Empty for everybody.
        var requirements: [Requirement] = []
        /// The value as a link to the Table entry, or the list entry, it comes from.
        var link: String?
        /// What an entry of a list Rule says; `nil` for a row of a Table.
        var listEntry: ListEntry?
        /// The text of the Table entry.
        var content = ""
    }

    /// Who may take an entry of a list, and its values by name in lower case.
    struct ListEntry: Equatable, Sendable {
        var requirements: [RuleStepRequirement] = []
        var values: [String: String] = [:]
    }

    typealias Requirement = RuleTableText.Requirement

    /// The rows of a Table. A dice table's entries are named by their rolls and hold the result; a list's entries are named
    /// by what they are.
    nonisolated static func rows(of table: CharacterRuleTable) -> [Row] {
        if !table.list.isEmpty { return listRows(of: table) }
        let rolls = table.rows.map { row in
            row.name.wholeMatch(of: #/\s*(\d+)(?:\s*[-–]\s*(\d+))?\s*/#).map { match in
                // A die has no more faces than this; a longer number is not one.
                let low = min(Int(match.1) ?? 0, RuleStepLines.largestNumber)
                let high = min(match.2.flatMap { Int($0) } ?? low, RuleStepLines.largestNumber)
                return max(1, high - low + 1)
            }
        }
        let tableId = UUID(uuidString: CharacterRuleTable.key(of: table.link))
        func linked(_ row: Row, entry: String) -> Row {
            guard let tableId, let entryId = table.entryIds[entry.lowercased()] else { return row }
            var row = row
            row.link = LinkBuilder.markdown(name: row.value, module: .table, itemId: tableId, entryId: entryId)
            return row
        }
        if !rolls.isEmpty, rolls.allSatisfy({ $0 != nil }) {
            return zip(table.rows, rolls).map { row, weight in
                linked(described(Row(value: row.content, weight: weight ?? 1, content: row.content), content: ""), entry: row.name)
            }
        }
        return table.rows.map { row in
            linked(
                described(Row(value: row.name, name: row.name, limits: limits(in: row.content), content: row.content), content: row.content),
                entry: row.name
            )
        }
    }

    /// The rows of a list Rule, each linked to its entry.
    private nonisolated static func listRows(of table: CharacterRuleTable) -> [Row] {
        let ruleId = UUID(uuidString: CharacterRuleTable.key(of: table.link))
        var seen: Set<String> = []
        return table.list.compactMap { entry in
            let name = entry.name.withoutLink().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(name.lowercased()).inserted else { return nil }
            var row = Row(value: name, name: name)
            row.link = ruleId.map { LinkBuilder.markdown(name: name, module: .rule, itemId: $0, entryId: entry.id) }
            row.listEntry = ListEntry(requirements: entry.requirements, values: values(in: entry.text))
            return row
        }
    }

    /// The lines "ZB: 0" or "ZB = 0" of an entry's text, by name in lower case; the first of a name counts.
    nonisolated static func values(in text: String) -> [String: String] {
        var values: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            // A line with a link is no value: its address has a colon of its own.
            guard !line.contains("]("), let match = line.wholeMatch(of: #/\s*([^:=]+?)\s*[:=]\s*(.+?)\s*/#) else { continue }
            let name = match.1.trimmingCharacters(in: CharacterSet(charactersIn: "*-• ")).lowercased()
            let value = match.2.trimmingCharacters(in: CharacterSet(charactersIn: "* "))
            if !name.isEmpty, values[name] == nil { values[name] = value }
        }
        return values
    }

    /// The limits a row of a point pool gives its value: "4-8" anywhere in its text.
    nonisolated static func limits(in text: String) -> ClosedRange<Int>? {
        guard let match = text.firstMatch(of: #/(\d+)\s*[-–]\s*(\d+)/#),
              let low = Int(match.1), let high = Int(match.2), low <= high, high <= RuleStepLines.largestNumber else { return nil }
        return low...high
    }

    /// `row` with the level, rank and classes its name and text give it.
    private nonisolated static func described(_ row: Row, content: String) -> Row {
        var row = row
        // "Akrobat 4 (III)": from level 4, three times.
        if let match = row.value.wholeMatch(of: #/(.+?)\s+(\d{1,2})\s*\(\s*([IVX]+|\d{1,2})\s*\)/#), let level = Int(match.2),
           let rank = RuleTableText.rank(String(match.3)) {
            row.value = String(match.1)
            row.level = level
            row.maximumRank = rank
            return row
        }
        let line = content.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        // "Stufe 3": the level of a spell.
        if let match = line.wholeMatch(of: #/\s*(?i:stufe|level|grad|rang|ระดับ)\s*(\d{1,2})\s*/#) {
            row.level = Int(match.1)
            return row
        }
        // "Zauber, Heiler 10: Preis: …" names a type and classes before its values.
        row.requirements = CharacterRuleRowValues.header(of: line)?.header.classes ?? RuleTableText.requirements(in: line)
        return row
    }
}

#endif

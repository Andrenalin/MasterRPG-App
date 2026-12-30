// @copyright André Trettin

import Foundation

/// A row of a bonus Table: "Elf" with "Volksbonus: Bewegung, Geschick oder Aura +1".
public struct RuleBonusRow: Equatable, Sendable {
    public var option: String
    public var amount: Int
    /// The names it adds to one of; words that name none ("Eine beliebige Eigenschaft") mean any of them.
    public var names: [String]

    /// The bonuses of a Table with a row for each people or class: `nil` when not every row is one.
    public static func rows(of table: [(name: String, content: String)]) -> [RuleBonusRow]? {
        let rows = table.compactMap { row -> RuleBonusRow? in
            let text = row.content.split(separator: ":").last.map(String.init) ?? row.content
            guard let match = text.wholeMatch(of: #/\s*(.+?)\s*\+\s*(\d+)\.?\s*/#), let amount = Int(match.2),
                  amount <= RuleStepLines.largestNumber else { return nil }
            let words = String(match.1)
            // "A, B und C +1" adds to all of them: not a choice this reads.
            guard words.firstMatch(of: #/\s(?:und|and|&)\s/#) == nil else { return nil }
            let names = words.replacing(#/\s+(?:oder|or|หรือ)\s+/#, with: ",").split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return RuleBonusRow(option: row.name, amount: amount, names: names)
        }
        return rows.count == table.count && rows.count > 1 ? rows : nil
    }

    /// One word in two forms: "Zauberw." and "Zauberwirker", "Elf" and "Elfen".
    public static func isSameWord(_ left: String, _ right: String) -> Bool {
        let left = left.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let right = right.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        guard left.count >= 3, right.count >= 3 else { return left == right }
        return left.hasPrefix(right) || right.hasPrefix(left)
    }

    /// The bonus steps of bonus rows for the value `choice`: an amount added to one of its names, under the case that the
    /// choice has that row's option. `spreads` are the names points are spread on: "any of them" is the spread that holds
    /// what the other rows name.
    public static func steps(of rows: [RuleBonusRow], choice: (name: String, options: [String]), spreads: [[String]]) -> [RuleStep] {
        let named = Set(rows.flatMap(\.names).map { $0.lowercased() })
        let any = spreads.max { left, right in
            left.filter { named.contains($0.lowercased()) }.count < right.filter { named.contains($0.lowercased()) }.count
        } ?? []
        let known = Set(spreads.flatMap { $0 }.map { $0.lowercased() })
        // The options no row names, and the rows that have none: "Zauberw." stands for "Heiler" and "Zauberer".
        let unnamed = choice.options.filter { option in !rows.contains { isSameWord(option, $0.option) } }
        let alone = rows.filter { row in !choice.options.contains { isSameWord($0, row.option) } }
        return rows.flatMap { row -> [RuleStep] in
            var options = choice.options.filter { isSameWord($0, row.option) }
            if options.isEmpty {
                options = alone.count == 1 && !unnamed.isEmpty ? unnamed : [row.option]
            }
            let listed = row.names.filter { known.contains($0.lowercased()) }
            let names = listed.isEmpty && !any.isEmpty ? any : row.names
            guard !names.isEmpty else { return [] }
            return options.map { option in
                RuleStep(
                    kind: .add, options: names, amount: row.amount,
                    conditions: [RuleStepCondition(name: choice.name, value: option)]
                )
            }
        }
    }
}

// @copyright André Trettin

#if !os(tvOS)

import Foundation
import GeneratorRPG

/// What a filled character sheet says about where the entries of talents, spells, weapons and armor go: the titles of
/// its tables, their columns and the names of its own values.
public struct CharacterRuleSheetHints: Sendable, Equatable {
    /// The title of the sheet's table of each kind ("Zauber").
    var groups: [CharacterRuleListPlan.Kind: String] = [:]
    /// The column of the bonus in each table: the one in front of the total, else the first ("ZB", "WB", "PA").
    var bonusColumns: [CharacterRuleListPlan.Kind: String] = [:]
    /// The names of the values that stand on their own ("Zaubern", "Schiessen").
    var values: [String] = []

    public init() {}

    public init(pairs: [CharacterSheetPair]) {
        var seen = Set<String>()
        for pair in pairs {
            guard !pair.table.isEmpty else {
                let label = Self.cased(pair.label)
                if !label.isEmpty, seen.insert(label.lowercased()).inserted { values.append(label) }
                continue
            }
            let kind = CharacterRuleListPlan.Kind(listName: pair.table)
            guard kind != .other else { continue }
            if groups[kind] == nil { groups[kind] = Self.cased(pair.table) }
            if bonusColumns[kind] == nil { bonusColumns[kind] = Self.bonusColumn(in: pair.value) }
        }
    }

    /// The name before the total of "ZB: +1; GESAMT: 17; …", else the first name.
    private static func bonusColumn(in value: String) -> String? {
        let names = value.split(separator: ";").compactMap { part -> String? in
            guard let colon = part.firstIndex(of: ":") else { return nil }
            let name = part[..<colon].trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : name
        }
        let total = names.firstIndex { ["gesamt", "total", "summe", "รวม"].contains($0.lowercased()) }
        if let total, total > 0 { return names[total - 1] }
        return total == nil ? names.first : nil
    }

    /// A label a sheet prints in capitals ("ZAUBER") as a word; a short one ("PA") stays.
    private static func cased(_ label: String) -> String {
        let text = label.trimmingCharacters(in: CharacterSet(charactersIn: ": ").union(.whitespacesAndNewlines))
        guard text.count > 3, text == text.uppercased() else { return text }
        return text.prefix(1) + text.dropFirst().lowercased()
    }
}

#endif

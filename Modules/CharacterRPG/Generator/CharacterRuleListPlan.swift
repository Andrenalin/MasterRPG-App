// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

/// How the entries a Character takes from one list are written: into which group, with which value, and whether they are
/// bought. Proposed from the list and a character sheet, and changed by the user before it is saved.
public struct CharacterRuleListPlan: Sendable, Equatable {
    public enum Kind: String, Sendable, CaseIterable {
        case talents, spells, weapons, armor, other

        /// The kind of a list or sheet table by its name.
        public init(listName: String) {
            let name = listName.lowercased()
            // Classes, schools and hero classes are chosen once and are no list of things to have.
            self = if ["klasse", "class", "schule", "school"].contains(where: name.contains) {
                .other
            } else if ["talent", "feat", "vorteil"].contains(where: name.contains) {
                .talents
            } else if ["zauber", "spell", "spruch", "sprüche", "คาถา"].contains(where: name.contains) {
                .spells
            } else if ["waffe", "weapon", "อาวุธ"].contains(where: name.contains) {
                .weapons
            } else if ["rüstung", "ruestung", "armor", "armour", "เกราะ"].contains(where: name.contains) {
                .armor
            } else {
                .other
            }
        }
    }

    public enum Value: String, Sendable, CaseIterable, Identifiable {
        /// The rank of the entry.
        case rank
        /// A value of the Character plus the bonus of the entry, rolled with a die.
        case calculated
        /// The bonus of the entry alone.
        case bonus

        public var id: String { rawValue }
    }

    /// The value of the Character the entries of one type calculate with.
    public struct Base: Sendable, Equatable, Identifiable {
        public var type: String
        public var name: String

        public var id: String { type }
    }

    public var kind: Kind
    public var group: String
    public var value: Value
    /// The line of an entry that holds its bonus ("ZB").
    public var bonusLine: String
    /// One for each type of entry: spells and aimed spells, melee and ranged weapons.
    public var bases: [Base]
    public var die: String
    /// The line of an entry that holds its price; empty when the entries are not bought.
    public var priceLine: String

    /// The proposal for a list.
    /// - Parameter entries: the name and text of each entry, with its lines "Name: Value".
    static func proposed(
        listName: String, entries: [(name: String, text: String)], hints: CharacterRuleSheetHints, language: String
    ) -> CharacterRuleListPlan {
        let kind = Kind(listName: listName)
        let words = Words(language: language)
        let lines = entries.map { CharacterRuleRun.values(in: $0.text) }
        var plan = CharacterRuleListPlan(
            kind: kind, group: hints.groups[kind] ?? words.group(of: kind) ?? listName, value: .rank, bonusLine: "",
            bases: [], die: "", priceLine: ""
        )
        switch kind {
        case .talents, .other:
            return plan
        case .spells, .weapons:
            plan.value = .calculated
            plan.die = "D20"
            plan.bonusLine = hints.bonusColumns[kind] ?? (kind == .spells ? words.spellBonus : words.weaponBonus)
            var types: [String] = []
            for (entry, line) in zip(entries, lines) {
                let type = words.type(of: entry.name, lines: line, kind: kind)
                if !types.contains(type) { types.append(type) }
            }
            plan.bases = types.map { Base(type: $0, name: words.base(for: $0, kind: kind, among: hints.values)) }
        case .armor:
            plan.value = .bonus
            plan.bonusLine = hints.bonusColumns[kind] ?? words.armorBonus
        }
        if kind == .weapons || kind == .armor {
            plan.priceLine = words.priceLines.first { name in lines.contains { $0[name.lowercased()] != nil } } ?? ""
        }
        return plan
    }

    /// The text of a list entry with the lines this plan reads: the value it calculates with, and a bonus of 0 where the
    /// entry has none.
    func completing(text: String, name: String, language: String) -> String {
        guard value != .rank, !bonusLine.isEmpty else { return text }
        let words = Words(language: language)
        let lines = CharacterRuleRun.values(in: text)
        var added: [String] = []
        if value == .calculated, lines[words.rollLine.lowercased()] == nil {
            let type = words.type(of: name, lines: lines, kind: kind)
            if let base = bases.first(where: { $0.type == type }) ?? bases.first, !base.name.isEmpty {
                added.append("\(words.rollLine): \(base.name)")
            }
        }
        if lines[bonusLine.lowercased()] == nil { added.append("\(bonusLine): 0") }
        return ([text] + added).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// The sub-step that writes an entry taken from the list.
    public func writeStep(language: String) -> RuleStep {
        var step = RuleStep(kind: .write, name: group)
        switch value {
        case .rank: break
        case .calculated:
            let words = Words(language: language)
            step.expression = bonusLine.isEmpty ? "{\(words.rollLine)}" : "{\(words.rollLine)} + \(bonusLine)"
            step.dice = die.trimmingCharacters(in: .whitespaces)
        case .bonus:
            step.expression = bonusLine
        }
        return step
    }

    /// Whether a value of a Rule holds money.
    public static func isMoney(_ name: String) -> Bool {
        ["gm", "gp", "gold", "goldmünzen", "geld", "money"].contains(name.lowercased())
    }

    /// The words a book of one language writes.
    struct Words {
        /// The line of an entry that names the value it calculates with.
        let rollLine: String
        let spellBonus: String
        let weaponBonus: String
        let armorBonus: String
        let priceLines: [String]
        private let language: String

        /// The value of a Character that holds its class.
        var classValue: String { language == "de" ? "Klasse" : language == "th" ? "อาชีพ" : "Class" }

        init(language: String) {
            let code = String(language.prefix(2))
            self.language = code
            switch code {
            case "de": (rollLine, spellBonus, weaponBonus, armorBonus) = ("Probe", "ZB", "WB", "PA")
            case "th": (rollLine, spellBonus, weaponBonus, armorBonus) = ("ทอย", "ZB", "WB", "PA")
            default: (rollLine, spellBonus, weaponBonus, armorBonus) = ("Roll", "SB", "WB", "AV")
            }
            priceLines = ["Preis", "Price", "Cost", "Kosten", "ราคา"]
        }

        func group(of kind: Kind) -> String? {
            let titles: [String]
            switch kind {
            case .talents: titles = ["Talente", "พรสวรรค์", "Talents"]
            case .spells: titles = ["Zauber", "คาถา", "Spells"]
            case .weapons: titles = ["Waffen", "อาวุธ", "Weapons"]
            case .armor: titles = ["Rüstungen", "เกราะ", "Armor"]
            case .other: return nil
            }
            return titles[language == "de" ? 0 : language == "th" ? 1 : 2]
        }

        /// "ranged" or "melee" for a weapon, by its name; the type a spell names ("Zielzauber"), else empty.
        func type(of name: String, lines: [String: String], kind: Kind) -> String {
            guard kind == .weapons else { return lines["type"] ?? lines["typ"] ?? lines["ชนิด"] ?? "" }
            let name = name.lowercased()
            let ranged = ["bogen", "armbrust", "schleuder", "wurf", "bow", "sling", "dart", "javelin", "pistol", "gewehr", "ธนู"]
            return ranged.contains(where: name.contains) ? Self.ranged : Self.melee
        }

        static let ranged = "ranged"
        static let melee = "melee"

        /// The value of the Character a type of entry calculates with: one of the sheet's values, else the usual one.
        func base(for type: String, kind: Kind, among values: [String]) -> String {
            let isAimed = kind == .spells && ["ziel", "target", "ranged", "เล็ง"].contains(where: type.lowercased().contains)
            let wanted: [String]
            let usual: [String]
            if kind == .weapons {
                let isRanged = type == Self.ranged
                wanted = isRanged ? ["schie", "shoot", "ranged", "fernkampf", "ยิง"] : ["schlag", "melee", "nahkampf", "strike", "โจมตี"]
                usual = isRanged ? ["Schießen", "ยิง", "Ranged Attack"] : ["Schlagen", "โจมตี", "Melee Attack"]
            } else {
                wanted = isAimed ? ["zielzaub", "targeted", "ranged spell"] : ["zaubern", "spellcast", "magic", "ร่าย"]
                usual = isAimed ? ["Zielzauber", "คาถาเล็งเป้า", "Targeted Spell"] : ["Zaubern", "ร่ายคาถา", "Spellcasting"]
            }
            for word in wanted {
                if let found = values.first(where: { $0.lowercased().hasPrefix(word) }) { return found }
            }
            return usual[language == "de" ? 0 : language == "th" ? 1 : 2]
        }
    }
}

#endif

// @copyright André Trettin

import CharacterRPG
import CoreRPG
import Foundation
import RuleRPG

/// Adds what Foundry VTT says about a talent, spell, weapon or armor to the Rules of the library with its name, as a
/// rulebook read from a PDF made them: the entry of a list, and the Rule of a row of a Table. What those have stays; only
/// what they lack is added.
@MainActor
struct FoundryRuleMerge {
    /// A Rule of the library, with the entry of a list where it is one.
    struct Target: Equatable {
        var ruleId: UUID
        var entryId: UUID?
    }

    /// - Parameters:
    ///   - rules: the Rules of the library that did not come from Foundry VTT.
    ///   - folderNames: the names of their folders by id, which name the kind of a row's Rule.
    init(rules: [RuleModel] = [], folderNames: [UUID: String] = [:]) {
        for rule in rules {
            if rule.entries.contains(where: { $0.step?.kind == .listEntry }) {
                let kind = CharacterRuleListKind(listName: rule.name)
                guard kind != .other else { continue }
                for entry in rule.entries where entry.step?.kind == .listEntry {
                    lists[Key(kind: kind, name: Self.folded(entry.name)), default: []]
                        .append(Target(ruleId: rule.id, entryId: entry.id))
                }
            } else if rule.entries.contains(where: { $0.kind == .value && $0.step?.kind == .set }),
                      let folder = rule.parentId.flatMap({ folderNames[$0] }) {
                let kind = CharacterRuleListKind(listName: folder)
                guard kind != .other else { continue }
                rows[Key(kind: kind, name: Self.folded(rule.name)), default: []].append(Target(ruleId: rule.id))
            } else {
                continue
            }
            library[rule.id] = rule
        }
    }

    private struct Key: Hashable {
        var kind: CharacterRuleListKind
        var name: String
    }

    private var lists: [Key: [Target]] = [:]
    private var rows: [Key: [Target]] = [:]
    private var library: [UUID: RuleModel] = [:]
    private var copies: [UUID: RuleModel] = [:]
    private var changedIds: [UUID] = []

    /// The Rules something was added to, as copies of the library's.
    var changed: [RuleModel] {
        changedIds.compactMap { copies[$0] }
    }

    /// Where a Foundry item of this name and type is in the library, the Rule of its own first; empty when no Rule has
    /// its name.
    /// - Parameter subtype: the type of the item in Foundry ("spell", "talent", "weapon", "armor" …).
    func targets(name: String, subtype: String) -> [Target] {
        guard let key = Self.key(name: name, subtype: subtype) else { return [] }
        return (rows[key] ?? []) + (lists[key] ?? [])
    }

    /// Adds the values of one Foundry item to the Rules of its name.
    /// - Parameter entries: its values, as the Rule made from it shows them.
    /// - Returns: the `targets` of the item.
    mutating func merge(name: String, subtype: String, description: String, entries: [RuleEntryModel]) -> [Target] {
        guard let key = Self.key(name: name, subtype: subtype) else { return [] }
        let found = targets(name: name, subtype: subtype)
        guard !found.isEmpty else { return [] }
        let values = Self.values(of: entries)
        for target in rows[key] ?? [] {
            fillRow(target.ruleId, kind: key.kind, values: values, description: description)
        }
        for target in lists[key] ?? [] {
            fillList(target, kind: key.kind, values: values)
        }
        return found
    }

    private static func key(name: String, subtype: String) -> Key? {
        let kind: CharacterRuleListKind
        switch subtype.lowercased() {
        case "spell": kind = .spells
        case "talent", "feat": kind = .talents
        case "weapon": kind = .weapons
        case "armor", "shield": kind = .armor
        default: return nil
        }
        return Key(kind: kind, name: folded(name))
    }

    private mutating func fillRow(
        _ ruleId: UUID, kind: CharacterRuleListKind, values: [String: String], description: String
    ) {
        guard let rule = copies[ruleId] ?? library[ruleId]?.copy() else { return }
        var entries = rule.entries
        let names = entries.filter { $0.kind == .value }.map { Self.folded($0.name) }
        let isEnglish = Self.isEnglish(names)
        var isChanged = false
        for line in Self.lines(of: kind, values: values, isEnglish: isEnglish) where !names.contains(where: line.names.contains) {
            entries.append(RuleEntryModel(
                id: UUID(), name: line.name, content: line.value, kind: .value,
                step: RuleStep(kind: .set, name: line.name, expression: line.value)
            ))
            isChanged = true
        }
        if isChanged { rule.entries = entries }
        if rule.description.isEmpty, !description.isEmpty {
            rule.description = description
            isChanged = true
        }
        keep(rule, isChanged: isChanged)
    }

    private mutating func fillList(_ target: Target, kind: CharacterRuleListKind, values: [String: String]) {
        guard let rule = copies[target.ruleId] ?? library[target.ruleId]?.copy(),
              let index = rule.entries.firstIndex(where: { $0.id == target.entryId }) else { return }
        var entries = rule.entries
        var text = entries[index].content.components(separatedBy: "\n")
        let names = text.map { Self.folded(String($0.prefix { $0 != ":" })) }
        let isEnglish = Self.isEnglish(names + [Self.folded(rule.name)])
        var isChanged = false
        for line in Self.lines(of: kind, values: values, isEnglish: isEnglish) {
            if let place = names.firstIndex(where: line.names.contains) {
                // A bare "0" is what "Apply Character Sheet…" writes where the book gave no bonus.
                let held = text[place].drop { $0 != ":" }.dropFirst().trimmingCharacters(in: .whitespaces)
                guard line.isBonus, held == "0", line.value != "+0" else { continue }
                text[place] = "\(text[place].prefix { $0 != ":" }): \(line.value)"
            } else {
                text.append("\(line.name): \(line.value)")
            }
            isChanged = true
        }
        if isChanged {
            entries[index].content = text.filter { !$0.isEmpty }.joined(separator: "\n")
            rule.entries = entries
        }
        keep(rule, isChanged: isChanged)
    }

    private mutating func keep(_ rule: RuleModel, isChanged: Bool) {
        copies[rule.id] = rule
        if isChanged, !changedIds.contains(rule.id) { changedIds.append(rule.id) }
    }

    private static func folded(_ name: String) -> String {
        name.withoutLink().trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    // MARK: - Lines

    /// A value as a rulebook names it.
    private struct Line {
        var name: String
        /// Every name a book may give it, folded.
        var names: Set<String>
        var value: String
        /// It is the bonus of the entry, which has a placeholder.
        var isBonus = false
    }

    /// The book writes English where the Rule does.
    private static func isEnglish(_ names: [String]) -> Bool {
        let english: Set<String> = [
            "sb", "av", "price", "cost", "range", "distance", "duration", "cooldown", "spells", "talents", "weapons", "armor"
        ]
        return names.contains(where: english.contains)
    }

    /// The values of `kind` that `values` of a Foundry item give, named as a German or an English book does.
    private static func lines(
        of kind: CharacterRuleListKind, values: [String: String], isEnglish: Bool
    ) -> [Line] {
        var lines: [Line] = []
        func add(_ german: String, _ english: String, _ others: [String], _ value: String?, isBonus: Bool = false) {
            guard let value, !value.isEmpty else { return }
            lines.append(Line(
                name: isEnglish ? english : german, names: Set(([german, english] + others).map(folded)),
                value: value, isBonus: isBonus
            ))
        }
        func signed(_ key: String) -> String? {
            values[key].flatMap { Int($0) }.map { $0 < 0 ? String($0) : "+\($0)" }
        }
        switch kind {
        case .spells:
            add("ZB", "SB", [], signed("spellModifier.numerical"), isBonus: true)
            add("Distanz", "Range", ["Reichweite", "Distance"], measured("maxDistance", in: values, isEnglish: isEnglish))
            add("Dauer", "Duration", ["Wirkdauer", "Wirkungsdauer"], measured("duration", in: values, isEnglish: isEnglish))
            add("Abklingzeit", "Cooldown", ["Abklingen"], cooldown(values["cooldownDuration"], isEnglish: isEnglish))
        case .weapons:
            add("WB", "WB", [], signed("weaponBonus"), isBonus: true)
        case .armor:
            add("PA", "AV", [], signed("armorValue").flatMap { $0 == "+0" ? nil : $0 }, isBonus: true)
        case .talents, .other:
            break
        }
        // Nothing costs nothing: 0 is what Foundry holds where nobody typed a price.
        let price = values["price"].flatMap { Double($0) == 0 ? nil : $0 }
        add("Preis", "Price", ["Cost", "Kosten"], price.map { $0 + (isEnglish ? "GP" : "GM") })
        return lines
    }

    /// A number with its unit, such as a distance or a duration.
    private static func measured(_ key: String, in values: [String: String], isEnglish: Bool) -> String? {
        guard let value = values["\(key).value"], !value.isEmpty, value != "null" else { return nil }
        let unit: String
        switch values["\(key).unit"] {
        case "meter": unit = "m"
        case "kilometer": unit = "km"
        case "rounds": unit = isEnglish ? " rounds" : " Runden"
        case "minutes": unit = isEnglish ? " minutes" : " Minuten"
        case "hours": unit = isEnglish ? " hours" : " Stunden"
        case "days": unit = isEnglish ? " days" : " Tage"
        default: unit = ""
        }
        return value + unit
    }

    private static func cooldown(_ value: String?, isEnglish: Bool) -> String? {
        switch value {
        case "0r": isEnglish ? "0 combat rounds" : "0 Kampfrunden"
        case "1r": isEnglish ? "1 combat round" : "1 Kampfrunde"
        case "2r": isEnglish ? "2 combat rounds" : "2 Kampfrunden"
        case "5r": isEnglish ? "5 combat rounds" : "5 Kampfrunden"
        case "10r": isEnglish ? "10 combat rounds" : "10 Kampfrunden"
        case "100r": isEnglish ? "100 combat rounds" : "100 Kampfrunden"
        case "1d": isEnglish ? "1 day" : "1 Tag"
        case "d20d": isEnglish ? "D20 days" : "W20 Tage"
        default: value
        }
    }

    /// The values of an item by their path ("maxDistance.value").
    private static func values(of entries: [RuleEntryModel]) -> [String: String] {
        let byId = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var values: [String: String] = [:]
        for entry in entries where entry.kind == .value {
            var path = [entry.name]
            var parent = entry.parentId
            while let id = parent, let group = byId[id], path.count < 8 {
                path.insert(group.name, at: 0)
                parent = group.parentId
            }
            if path.first == "system" { path.removeFirst() }
            values[path.joined(separator: ".")] = entry.content.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return values
    }
}

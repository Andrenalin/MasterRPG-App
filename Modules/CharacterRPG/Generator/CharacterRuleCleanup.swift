// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// What code puts right in the actions a model wrote: the models read the words well and the tables and sums badly.
enum CharacterRuleCleanup {
    typealias Actions = [UUID: [CharacterRuleAction]]

    static func cleaned(_ actions: Actions, rule: CharacterCreationRule, tables: [CharacterRuleTable]) -> Actions {
        withoutDoubledBonuses(withBonusTables(withoutSharedNames(actions), rule: rule, tables: tables))
    }

    /// A spread that lists the names of a smaller one too ("8 on ST … AU, KÖR, AGI, GEI") loses them.
    static func withoutSharedNames(_ actions: Actions) -> Actions {
        let spreads = actions.values.flatMap { $0 }.compactMap { action -> Set<String>? in
            guard case let .spread(_, names, _, _) = action.kind else { return nil }
            return Set(names.map { $0.lowercased() })
        }
        return actions.mapValues { actions in
            actions.map { action in
                var action = action
                guard case let .spread(total, names, minimum, maximum) = action.kind else { return action }
                let own = Set(names.map { $0.lowercased() })
                let smaller = spreads.filter { $0.isStrictSubset(of: own) }.reduce(into: Set<String>()) { $0.formUnion($1) }
                action.kind = .spread(total: total, names: names.filter { !smaller.contains($0.lowercased()) }, minimum: minimum, maximum: maximum)
                return action
            }
        }
    }

    /// A row of a bonus table: "Elf" with "Volksbonus: Bewegung, Geschick oder Aura +1".
    private struct BonusRow {
        var option: String
        var amount: Int
        /// The names it adds to one of; words that name none ("Eine beliebige Eigenschaft") mean any of them.
        var names: [String]
    }

    private static func bonusRows(of table: CharacterRuleTable) -> [BonusRow]? {
        let rows = table.rows.compactMap { row -> BonusRow? in
            let text = row.content.split(separator: ":").last.map(String.init) ?? row.content
            guard let match = text.wholeMatch(of: #/\s*(.+?)\s*\+\s*(\d+)\.?\s*/#), let amount = Int(match.2) else { return nil }
            let names = String(match.1).replacing(#/\s+(?:oder|or)\s+/#, with: ",").split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return BonusRow(option: row.name, amount: amount, names: names)
        }
        return rows.count == table.rows.count && rows.count > 1 ? rows : nil
    }

    /// The bonuses of a table with a row for each people or class are written from the table itself: an `add` for each row,
    /// under the case that the choice has that row's option. They take the place of what the model wrote for them.
    static func withBonusTables(_ actions: Actions, rule: CharacterCreationRule, tables: [CharacterRuleTable]) -> Actions {
        let all = rule.steps.flatMap { actions[$0.id] ?? [] }
        // The values that are chosen, with their options.
        var choices: [(name: String, options: [String])] = []
        for action in all {
            switch action.kind {
            case let .choose(name, _, options): choices.append((name, options))
            case let .pick(name, link):
                // What a run gives for this pick: a dice table's results, not its rolls.
                let key = CharacterRuleTable.key(of: link)
                let table = tables.first { CharacterRuleTable.key(of: $0.link) == key }
                choices.append((name, table.map { CharacterGeneratorModel.rows(of: $0).map(\.value) } ?? []))
            default: break
            }
        }
        let spreads = all.compactMap { action -> [String]? in
            if case let .spread(_, names, _, _) = action.kind { names } else { nil }
        }

        var result = actions
        var written: [UUID: [CharacterRuleAction]] = [:]
        var replaced = Set<UUID>()
        var conditionNames = Set<String>()
        for table in tables {
            guard let rows = bonusRows(of: table), let step = rule.steps.first(where: { CharacterRuleTable.isLinked(table, in: $0.text) }),
                  let choice = choices.first(where: { choice in rows.filter { row in choice.options.contains { isSameWord($0, row.option) } }.count > 1 })
            else { continue }
            // "Any of them": the spread that holds what the other rows name.
            let named = Set(rows.flatMap(\.names).map { $0.lowercased() })
            let any = spreads.max { left, right in
                left.filter { named.contains($0.lowercased()) }.count < right.filter { named.contains($0.lowercased()) }.count
            } ?? []
            let known = Set(spreads.flatMap { $0 }.map { $0.lowercased() })
            // The options no row names, and the rows that have none: "Zauberw." stands for "Heiler" and "Zauberer".
            let unnamed = choice.options.filter { option in !rows.contains { isSameWord(option, $0.option) } }
            let alone = rows.filter { row in !choice.options.contains { isSameWord($0, row.option) } }
            for row in rows {
                var options = choice.options.filter { isSameWord($0, row.option) }
                if options.isEmpty {
                    options = alone.count == 1 && !unnamed.isEmpty ? unnamed : [row.option]
                }
                let listed = row.names.filter { known.contains($0.lowercased()) }
                let names = listed.isEmpty ? any : row.names
                guard !names.isEmpty else { continue }
                written[step.id, default: []] += options.map { option in
                    CharacterRuleAction(.add(amount: row.amount, names: names), if: CharacterRuleAction.Condition(name: choice.name, value: option))
                }
            }
            // Every step that shows the table may have written its bonuses.
            replaced.formUnion(rule.steps.filter { CharacterRuleTable.isLinked(table, in: $0.text) }.map(\.id))
            conditionNames.insert(choice.name.lowercased())
        }
        guard !written.isEmpty else { return actions }

        let properties = Set(spreads.flatMap { $0 }.map { $0.lowercased() })
        // What the tables give, without the case it counts in: an `add` without a case that says the same is a bonus written twice.
        let writtenBonuses = written.values.flatMap { $0 }.compactMap { action -> (amount: Int, names: Set<String>)? in
            guard case let .add(amount, names) = action.kind else { return nil }
            return (amount, Set(names.map { $0.lowercased() }))
        }
        for (id, actions) in result {
            result[id] = actions.filter { action in
                switch action.kind {
                case let .add(amount, names):
                    // Points to spend that a choice brings (a talent point) are no bonus of these tables.
                    let isBonus = names.allSatisfy { properties.contains($0.lowercased()) }
                    // A rule of its own ("every character adds 1 to one of them") stays, unless a step that shows the tables has it.
                    let dependsOnThem = action.condition.map { conditionNames.contains($0.name.lowercased()) }
                        ?? writtenBonuses.contains { $0.amount == amount && $0.names == Set(names.map { $0.lowercased() }) }
                    return !(isBonus && (replaced.contains(id) || dependsOnThem))
                case let .choose(_, _, options):
                    return !(replaced.contains(id) && options.filter { properties.contains($0.lowercased()) }.count * 2 > options.count)
                default:
                    return true
                }
            }
        }
        for (id, bonuses) in written {
            result[id, default: []] += bonuses
        }
        return result
    }

    /// One word in two forms: "Zauberw." and "Zauberwirker", "Elf" and "Elfen".
    private static func isSameWord(_ left: String, _ right: String) -> Bool {
        let left = left.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let right = right.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        guard left.count >= 3, right.count >= 3 else { return left == right }
        return left.hasPrefix(right) || right.hasPrefix(left)
    }

    /// The models like to write a bonus twice: as a choice of the name and as the `add` that picks it itself. A `choose`
    /// that offers what an `add` of the same case adds to is dropped.
    static func withoutDoubledBonuses(_ actions: Actions) -> Actions {
        let added = actions.values.flatMap { $0 }.compactMap { action -> (Set<String>, CharacterRuleAction.Condition?)? in
            guard case let .add(_, names) = action.kind else { return nil }
            return (Set(names.map { $0.lowercased() }), action.condition)
        }
        return actions.mapValues { actions in
            actions.filter { action in
                guard case let .choose(_, _, options) = action.kind else { return true }
                let offered = Set(options.map { $0.lowercased() })
                return !added.contains { $0.0 == offered && $0.1 == action.condition }
            }
        }
    }
}

#endif

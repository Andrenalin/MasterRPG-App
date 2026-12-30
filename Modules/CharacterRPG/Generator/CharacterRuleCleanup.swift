// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

/// What code puts right in the steps a model wrote: the models read the words well and the tables and sums badly.
enum CharacterRuleCleanup {
    typealias Steps = [UUID: [RuleStep]]

    static func cleaned(_ steps: Steps, rule: CharacterCreationRule, tables: [CharacterRuleTable]) -> Steps {
        withoutDoubledBonuses(withBonusTables(withoutSharedNames(steps), rule: rule, tables: tables))
    }

    /// A spread that lists the names of a smaller one too ("8 on ST … AU, KÖR, AGI, GEI") loses them.
    static func withoutSharedNames(_ steps: Steps) -> Steps {
        let spreads = steps.values.flatMap { $0 }.filter { $0.kind == .spread }
        return steps.mapValues { steps in
            steps.map { step in
                guard step.kind == .spread else { return step }
                let applying = spreads.filter { applies($0, wherever: step) }.map { Set($0.options.map { $0.lowercased() }) }
                var step = step
                let own = Set(step.options.map { $0.lowercased() })
                let smaller = applying.filter { $0.isStrictSubset(of: own) }.reduce(into: Set<String>()) { $0.formUnion($1) }
                step.options = step.options.filter { !smaller.contains($0.lowercased()) }
                return step
            }
        }
    }

    /// Whether `other` hands its points out whenever `step` does: without conditions and levels of its own, or with the same.
    private static func applies(_ other: RuleStep, wherever step: RuleStep) -> Bool {
        (other.conditions.isEmpty || other.conditions == step.conditions)
            && (other.fromLevel <= 1 || other.fromLevel == step.fromLevel)
            && (other.toLevel == 0 || other.toLevel == step.toLevel)
            && (other.everyLevels <= 1 || other.everyLevels == step.everyLevels)
    }

    /// The bonuses of a table with a row for each people or class are written from the table itself: an `add` for each row,
    /// under the case that the choice has that row's option. They take the place of what the model wrote for them.
    static func withBonusTables(_ steps: Steps, rule: CharacterCreationRule, tables: [CharacterRuleTable]) -> Steps {
        let all = rule.steps.flatMap { steps[$0.id] ?? [] }
        // The values that are chosen, with their options.
        var choices: [(name: String, options: [String])] = []
        for step in all where step.kind == .choice {
            var options = step.options
            // What a run gives for a Table: a dice table's results, not its rolls.
            for link in step.tables.map(\.link) {
                let key = CharacterRuleTable.key(of: link)
                if let table = tables.first(where: { CharacterRuleTable.key(of: $0.link) == key }) {
                    options += CharacterRuleRun.rows(of: table).map(\.value)
                }
            }
            choices.append((step.name, options))
        }
        let spreads = all.filter { $0.kind == .spread }.map(\.options)

        var result = steps
        var written: [UUID: [RuleStep]] = [:]
        var replaced = Set<UUID>()
        var conditionNames = Set<String>()
        for table in tables {
            guard let rows = RuleBonusRow.rows(of: table.rows),
                  let entry = rule.steps.first(where: { CharacterRuleTable.isLinked(table, in: $0.text) }),
                  let choice = choices.first(where: { choice in
                      rows.filter { row in choice.options.contains { RuleBonusRow.isSameWord($0, row.option) } }.count > 1
                  })
            else { continue }
            written[entry.id, default: []] += RuleBonusRow.steps(of: rows, choice: choice, spreads: spreads)
            // Every step that shows the table may have written its bonuses.
            replaced.formUnion(rule.steps.filter { CharacterRuleTable.isLinked(table, in: $0.text) }.map(\.id))
            conditionNames.insert(choice.name.lowercased())
        }
        guard !written.isEmpty else { return steps }

        let properties = Set(spreads.flatMap { $0 }.map { $0.lowercased() })
        // What the tables give, without the case it counts in: an `add` without a case that says the same is a bonus written twice.
        let writtenBonuses = written.values.flatMap { $0 }.map { step in
            (amount: step.amount, names: Set(step.options.map { $0.lowercased() }))
        }
        for (id, steps) in result {
            result[id] = steps.filter { step in
                switch step.kind {
                case .add:
                    let names = Set(step.options.map { $0.lowercased() })
                    // Points to spend that a choice brings (a talent point) are no bonus of these tables.
                    let isBonus = names.isSubset(of: properties)
                    // A rule of its own ("every character adds 1 to one of them") stays, unless a step that shows the tables has it.
                    let dependsOnThem = step.conditions.first.map { conditionNames.contains($0.name.lowercased()) }
                        ?? writtenBonuses.contains { $0.amount == step.amount && $0.names == names }
                    return !(isBonus && (replaced.contains(id) || dependsOnThem))
                case .choice:
                    return !(replaced.contains(id) && step.tables.isEmpty
                        && step.options.filter { properties.contains($0.lowercased()) }.count * 2 > step.options.count)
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

    /// The models like to write a bonus twice: as a choice of the name and as the `add` that picks it itself. A choice
    /// that offers what an `add` of the same case adds to is dropped.
    static func withoutDoubledBonuses(_ steps: Steps) -> Steps {
        let added = steps.values.flatMap { $0 }.filter { $0.kind == .add }.map { step in
            (Set(step.options.map { $0.lowercased() }), step.conditions)
        }
        return steps.mapValues { steps in
            steps.filter { step in
                guard step.kind == .choice, step.tables.isEmpty else { return true }
                let offered = Set(step.options.map { $0.lowercased() })
                return !added.contains { $0.0 == offered && $0.1 == step.conditions }
            }
        }
    }
}

#endif

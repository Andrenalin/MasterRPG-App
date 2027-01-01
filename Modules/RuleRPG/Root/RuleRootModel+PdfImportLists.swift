// @copyright André Trettin

#if !os(tvOS)

import CharacterRPG
import CoreRPG
import Foundation
import GeneratorRPG

/// A list Rule a PDF import made, as the steps take from it.
struct RulePdfMadeList: Equatable {
    /// The link to the list Rule.
    var link: String
    var plan: CharacterRuleListPlan
}

extension RuleRootModel {
    /// The derived steps with the list Rules in place of the Tables they were made of: talents and spells are taken from
    /// their list, with its conditions, and written into their group, and creation buys a weapon and an armor.
    /// - Parameters:
    ///   - names: the names of the Tables by their numbers, which say what a step takes.
    ///   - lists: the list Rules made, in the order of their Tables.
    ///   - lastParagraph: where a step stands that no paragraph is about.
    static func usingLists(
        _ derivation: RulePdfDerivation, names: [String], lists: [RulePdfMadeList], lastParagraph: Int, language: String
    ) -> RulePdfDerivation {
        guard !lists.isEmpty else { return derivation }
        let byKind = Dictionary(grouping: lists, by: \.plan.kind)

        func rewired(_ derived: RulePdfDerivedStep) -> RulePdfDerivedStep {
            guard derived.step.kind == .choice,
                  let number = derived.step.tables.lazy.compactMap({ RulePdfStepDeriver.tableNumber($0.link) }).first,
                  names.indices.contains(number) else { return derived }
            // A Table of spells may be named after its school: then the step says what it takes.
            let kind = [names[number], derived.step.name].lazy.map(CharacterRuleListPlan.Kind.init(listName:))
                .first { $0 != .other } ?? .other
            guard kind == .talents || kind == .spells, let found = byKind[kind], let first = found.first else { return derived }
            var derived = derived
            // The entries of a list say who may take them, so no Table needs a condition of its own.
            derived.step.tables = found.map { RuleStepTable(link: $0.link) }
            derived.step.entriesAreValues = false
            derived.substeps = [.init(title: first.plan.group, step: first.plan.writeStep(language: language))]
            return derived
        }

        var result = derivation
        result.creation = derivation.creation.map(rewired)
        result.levelUp = derivation.levelUp.map(rewired)

        let money = result.creation.first { derived in
            derived.step.kind == .set && CharacterRuleListPlan.isMoney(derived.step.name)
                && Int(derived.step.expression) != nil
        }
        for kind in [CharacterRuleListPlan.Kind.weapons, .armor] {
            guard let list = byKind[kind]?.first else { continue }
            var step = RuleStep(kind: .choice, name: list.plan.group, tables: (byKind[kind] ?? []).map { RuleStepTable(link: $0.link) })
            if let money, !list.plan.priceLine.isEmpty {
                step.paidFrom = money.step.name
                step.priceLine = list.plan.priceLine
            }
            result.creation.append(RulePdfDerivedStep(
                paragraph: money?.paragraph ?? lastParagraph, title: list.plan.group, step: step,
                substeps: [.init(title: list.plan.group, step: list.plan.writeStep(language: language))]
            ))
        }
        return result
    }
}

#endif

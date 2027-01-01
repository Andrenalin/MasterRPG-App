// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import NaturalLanguage

/// "Apply Character Sheet…": the steps of a creation or level-up Rule take from the list Rules, with their conditions, and
/// write what they take into the groups of the sheet.
enum CharacterRuleSheetRewrite {
    struct List: Equatable {
        var link: String
        var plan: CharacterRuleListPlan
    }

    /// The names a Character's class goes by.
    private static let classNames: Set<String> = ["klasse", "class", "อาชีพ"]

    /// The value of the class as the steps name it; `nil` when none chooses or sets it.
    static func classValue(of steps: [CharacterCreationRule.Step]) -> String? {
        steps.compactMap(\.step).first { step in
            [.choice, .set].contains(step.kind) && classNames.contains(step.name.lowercased())
        }?.name
    }

    /// Conditions that ask for the class under another of its names ask for what the Rules choose: "Class = ZAW" for
    /// "Klasse = Zauberwirker", "Class = Heiler" for "Zauberschule = Heiler", else for `classValue`. A list filled
    /// without these would offer nothing. Conditions on other values stay.
    static func renaming(
        _ requirements: [RuleStepRequirement], classValue: String, options: [CharacterRuleListFill.ClassOption]
    ) -> [RuleStepRequirement] {
        requirements.map { requirement in
            guard classNames.contains(requirement.name.lowercased()) else { return requirement }
            var requirement = requirement
            if let found = CharacterRuleListFill.option(for: requirement.value, among: options) {
                (requirement.name, requirement.value) = (found.name, found.value)
            } else {
                requirement.name = classValue
            }
            return requirement
        }
    }

    /// What the choices of the steps offer besides things to have: classes, schools, peoples, hero classes.
    /// - Parameter rows: the names in the Table or list of a link.
    static func classOptions(
        of steps: [CharacterCreationRule.Step], rows: (String) -> [String]
    ) -> [CharacterRuleListFill.ClassOption] {
        steps.compactMap(\.step)
            .filter { $0.kind == .choice && CharacterRuleListPlan.Kind(listName: $0.name) == .other }
            .flatMap { step in
                (step.options + step.tables.flatMap { rows($0.link) })
                    .map { CharacterRuleListFill.ClassOption(name: step.name, value: $0) }
            }
    }

    /// What a choice takes, by the names of its Tables and its own; `nil` for another step and for anything else.
    static func kind(of step: RuleStep, tableName: (String) -> String?) -> CharacterRuleListPlan.Kind? {
        guard step.kind == .choice, !step.tables.isEmpty else { return nil }
        let names = step.tables.compactMap { tableName($0.link) } + [step.name]
        return names.lazy.map(CharacterRuleListPlan.Kind.init(listName:)).first { $0 != .other }
    }

    /// The steps with each choice of talents, spells, weapons or armor taking from the lists of that kind, a write step
    /// under it. A creation Rule that buys no weapon or armor yet gets a step for it.
    /// - Parameter tableName: the name of the Table or list a link of a step names.
    static func steps(
        _ steps: [CharacterCreationRule.Step], lists: [List], isCreation: Bool, language: String,
        tableName: (String) -> String?
    ) -> [CharacterCreationRule.Step] {
        guard !lists.isEmpty else { return steps }
        let byKind = Dictionary(grouping: lists.filter { $0.plan.kind != .other }, by: \.plan.kind)
        let money = steps.compactMap(\.step).first { step in
            step.kind == .set && CharacterRuleListPlan.isMoney(step.name) && Int(step.expression) != nil
        }?.name
        var result = steps
        var handled: Set<CharacterRuleListPlan.Kind> = []

        /// The choice and its write sub-step.
        func take(_ found: [List], into step: inout RuleStep) -> RuleStep {
            let plan = found[0].plan
            step.tables = found.map { RuleStepTable(link: $0.link) }
            step.entriesAreValues = false
            if plan.kind == .weapons || plan.kind == .armor, let money, !plan.priceLine.isEmpty {
                step.paidFrom = money
                step.priceLine = plan.priceLine
            }
            return plan.writeStep(language: language)
        }

        for id in steps.map(\.id) {
            guard let index = result.firstIndex(where: { $0.id == id }), var step = result[index].step,
                  let kind = kind(of: step, tableName: tableName), let found = byKind[kind] else { continue }
            let write = take(found, into: &step)
            result[index].step = step
            handled.insert(kind)
            if let child = result.firstIndex(where: { $0.parentId == id && $0.step?.kind == .write }) {
                result[child].step = write
                result[child].title = write.name
            } else {
                result.insert(.init(id: UUID(), title: write.name, text: "", step: write, parentId: id), at: index + 1)
            }
        }
        guard isCreation else { return result }
        for kind in [CharacterRuleListPlan.Kind.weapons, .armor] where !handled.contains(kind) {
            guard let found = byKind[kind] else { continue }
            var step = RuleStep(kind: .choice, name: found[0].plan.group)
            let write = take(found, into: &step)
            let id = UUID()
            result.append(.init(id: id, title: step.name, text: "", step: step))
            result.append(.init(id: UUID(), title: write.name, text: "", step: write, parentId: id))
        }
        return result
    }

    /// The language of the words of these entries, which their new lines are written in.
    static func language(of texts: [String]) -> String {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.german, .english, .thai]
        recognizer.processString(texts.joined(separator: "\n"))
        return recognizer.dominantLanguage?.rawValue ?? "de"
    }
}

#endif

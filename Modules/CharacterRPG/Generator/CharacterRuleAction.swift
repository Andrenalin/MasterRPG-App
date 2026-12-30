// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

/// One step of a Rule as the generator runs it: the typed step of an entry, the level it is run at and its sub-steps.
struct CharacterRuleAction: Equatable, Sendable {
    var step: RuleStep
    /// The level the step is run at: 1 for creation, higher for the steps of a level-up Rule.
    var level = 1
    /// Run once for every entry the step chooses or takes.
    var substeps: [CharacterRuleAction] = []

    init(_ step: RuleStep, level: Int = 1, substeps: [CharacterRuleAction] = []) {
        self.step = step
        self.level = level
        self.substeps = substeps
    }

    /// The highest level a Character is made with.
    static let largestLevel = 30

    /// The placeholder of a sub-step for the name of the entry it runs for.
    static let entryPlaceholder = "{entry}"

    /// The values a step with a choice is about, to name it to VoiceOver.
    var slotName: String {
        switch step.kind {
        case .choice, .take, .set, .formula, .spend: step.name
        case .spread, .add: step.options.formatted(.list(type: .and))
        case .pool: step.tables.map { LinkBuilder.labels(in: $0.link) }.formatted(.list(type: .and))
        case .write: step.name
        case .blueprint, .group, .listEntry: ""
        }
    }

    /// The step for one entry of its parent: `{entry}` stands for its name.
    func scoped(to entry: String) -> CharacterRuleAction {
        func scope(_ text: String) -> String {
            text.replacing(Self.entryPlaceholder, with: entry)
        }
        var action = self
        action.step.name = scope(step.name)
        action.step.options = step.options.map(scope)
        action.step.countFrom = scope(step.countFrom)
        action.step.expression = step.kind == .blueprint ? step.expression : scope(step.expression)
        action.step.costs = step.costs.map { RuleStepCost(name: scope($0.name), cost: $0.cost, maximum: $0.maximum) }
        action.step.conditions = step.conditions.map { condition in
            RuleStepCondition(name: scope(condition.name), comparison: condition.comparison, value: scope(condition.value))
        }
        return action
    }

    /// The steps of a Rule in their order. The conditions and levels of an entry that only groups (no step, or a `group`)
    /// hold for the entries below it; the entries below a step that chooses or takes are its sub-steps.
    static func actions(of rule: CharacterCreationRule) -> [CharacterRuleAction] {
        let ids = Set(rule.steps.map(\.id))
        let children = Dictionary(grouping: rule.steps) { step -> UUID? in
            step.parentId.flatMap { ids.contains($0) && $0 != step.id ? $0 : nil }
        }
        var visited: Set<UUID> = []

        func walk(_ entries: [CharacterCreationRule.Step], conditions: [RuleStepCondition], from: Int, to: Int) -> [CharacterRuleAction] {
            entries.flatMap { entry -> [CharacterRuleAction] in
                guard visited.insert(entry.id).inserted else { return [] }
                let below = children[entry.id] ?? []
                // A list entry is not run: a choice takes it.
                guard var step = entry.step, step.kind != .listEntry else {
                    return walk(below, conditions: conditions, from: from, to: to)
                }
                step.conditions = conditions + step.conditions
                // A name left empty or written twice in the editor is no option of its own.
                var options: Set<String> = []
                step.options = step.options.filter { !$0.allSatisfy(\.isWhitespace) && options.insert($0).inserted }
                var costs: Set<String> = []
                step.costs = step.costs.filter { !$0.name.allSatisfy(\.isWhitespace) && costs.insert($0.name).inserted }
                step.fromLevel = max(step.fromLevel, from)
                step.toLevel = [step.toLevel, to].filter { $0 > 0 }.min() ?? 0
                if step.kind == .group {
                    return walk(below, conditions: step.conditions, from: step.fromLevel, to: step.toLevel)
                }
                if step.kind.givesEntries {
                    return [CharacterRuleAction(step, substeps: walk(below, conditions: [], from: 0, to: 0))]
                }
                return [CharacterRuleAction(step)] + walk(below, conditions: conditions, from: from, to: to)
            }
        }
        return walk(children[nil] ?? [], conditions: [], from: 0, to: 0)
    }

    /// The action run at `level`, `nil` when it does not count there.
    func at(level: Int) -> CharacterRuleAction? {
        guard step.applies(atLevel: level) else { return nil }
        var action = self
        action.level = level
        action.substeps = substeps.compactMap { $0.at(level: level) }
        return action
    }
}

#endif

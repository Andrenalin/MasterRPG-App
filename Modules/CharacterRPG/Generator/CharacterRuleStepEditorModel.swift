// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import Observation

/// A Table a step can name.
public struct CharacterRuleTableChoice: Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String

    public init(id: UUID, name: String, module: NetworkModules = .table) {
        self.id = id
        self.name = name
        self.module = module
    }

    /// `.rule` for a list Rule.
    public var module: NetworkModules

    /// The link to it, as a step holds it.
    public var link: String {
        LinkBuilder.markdown(name: name, module: module, itemId: id)
    }
}

/// An entry of a Rule in the tree of its steps.
struct CharacterRuleStepRow: Equatable, Identifiable {
    var step: CharacterCreationRule.Step
    var depth: Int

    var id: UUID { step.id }
}

/// The steps of one Rule, each changed with the fields of its kind. Every change is written into the Rule at once.
@MainActor @Observable
final class CharacterRuleStepEditorModel {
    init(
        ruleId: UUID, rule: @escaping @MainActor (UUID) -> CharacterCreationRule?,
        tables: [CharacterRuleTableChoice], lists: [CharacterRuleTableChoice] = [],
        save: @escaping @MainActor ([CharacterCreationRule.Step], UUID) -> Void
    ) {
        self.ruleId = ruleId
        self.tables = tables
        // A Rule does not take from itself.
        self.lists = lists.filter { $0.id != ruleId }
        self.save = save
        let loaded = rule(ruleId)
        ruleName = loaded?.name ?? ""
        steps = loaded?.steps ?? []
    }

    let ruleName: String
    let tables: [CharacterRuleTableChoice]
    let lists: [CharacterRuleTableChoice]
    private(set) var steps: [CharacterCreationRule.Step]

    private let ruleId: UUID
    private let save: @MainActor ([CharacterCreationRule.Step], UUID) -> Void

    /// A list Rule, such as the talents: its entries are offered to a Character, not run.
    var isList: Bool {
        steps.contains { $0.step?.kind == .listEntry }
    }

    /// The entries with their sub-steps under them.
    var rows: [CharacterRuleStepRow] {
        let ids = Set(steps.map(\.id))
        let children = Dictionary(grouping: steps) { step -> UUID? in
            step.parentId.flatMap { ids.contains($0) && $0 != step.id ? $0 : nil }
        }
        var rows: [CharacterRuleStepRow] = []
        var visited: Set<UUID> = []
        func walk(_ parent: UUID?, depth: Int) {
            for step in children[parent] ?? [] where visited.insert(step.id).inserted {
                rows.append(CharacterRuleStepRow(step: step, depth: depth))
                walk(step.id, depth: depth + 1)
            }
        }
        walk(nil, depth: 0)
        return rows
    }

    func step(_ id: UUID) -> CharacterCreationRule.Step? {
        steps.first { $0.id == id }
    }

    func subSteps(of id: UUID) -> [CharacterCreationRule.Step] {
        steps.filter { $0.parentId == id }
    }

    /// Takes over the fields of a step.
    func update(_ step: CharacterCreationRule.Step) {
        guard let index = steps.firstIndex(where: { $0.id == step.id }), steps[index] != step else { return }
        steps[index] = step
        write()
    }

    /// A new step at the end, or a sub-step of `parentId`.
    @discardableResult
    func add(to parentId: UUID? = nil) -> UUID {
        // In a list Rule the next section is another entry of the list.
        let isListEntry = parentId == nil && isList
        let step = CharacterCreationRule.Step(
            id: UUID(), title: "", text: "", step: RuleStep(kind: isListEntry ? .listEntry : .choice), parentId: parentId
        )
        steps.append(step)
        write()
        return step.id
    }

    /// The sub-step that writes what a choice takes into `group`, with its rank.
    func addWrite(to parentId: UUID, group: String) {
        steps.append(CharacterCreationRule.Step(
            id: UUID(), title: group, text: "", step: RuleStep(kind: .write, name: group), parentId: parentId
        ))
        write()
    }

    /// The step with everything under it.
    func remove(_ id: UUID) {
        var removed: Set<UUID> = [id]
        var grew = true
        while grew {
            grew = false
            for step in steps where !removed.contains(step.id) && step.parentId.map(removed.contains) == true {
                removed.insert(step.id)
                grew = true
            }
        }
        steps.removeAll { removed.contains($0.id) }
        write()
    }

    /// Moves a step one place up or down among the steps beside it.
    func move(_ id: UUID, by offset: Int) {
        guard let index = steps.firstIndex(where: { $0.id == id }) else { return }
        let beside = steps.indices.filter { steps[$0].parentId == steps[index].parentId }
        guard let place = beside.firstIndex(of: index), beside.indices.contains(place + offset) else { return }
        steps.swapAt(index, beside[place + offset])
        write()
    }

    private func write() {
        save(steps, ruleId)
    }
}

#endif

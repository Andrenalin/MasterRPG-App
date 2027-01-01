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
public final class CharacterRuleStepEditorModel {
    init(
        ruleId: UUID, rule: @escaping @MainActor (UUID) -> CharacterCreationRule?,
        tables: [CharacterRuleTableChoice], lists: [CharacterRuleTableChoice] = [],
        save: @escaping @MainActor ([CharacterCreationRule.Step], UUID) -> Void
    ) {
        self.ruleId = ruleId
        self.rule = rule
        self.tables = tables
        // A Rule does not take from itself.
        self.lists = lists.filter { $0.id != ruleId }
        self.save = save
        let loaded = rule(ruleId)
        ruleName = loaded?.name ?? ""
        steps = loaded?.steps ?? []
    }

    private(set) var ruleName: String
    let tables: [CharacterRuleTableChoice]
    let lists: [CharacterRuleTableChoice]
    private(set) var steps: [CharacterCreationRule.Step]

    public let ruleId: UUID
    private let rule: @MainActor (UUID) -> CharacterCreationRule?
    private let save: @MainActor ([CharacterCreationRule.Step], UUID) -> Void

    /// Takes over what changed in the Rule elsewhere, such as by an undo, a sync or another editor.
    public func reload() {
        guard let loaded = rule(ruleId) else { return }
        ruleName = loaded.name
        if steps != loaded.steps { steps = loaded.steps }
    }

    /// A list Rule, such as the talents: its entries are offered to a Character, not run.
    var isList: Bool {
        steps.contains { $0.step?.kind == .listEntry }
    }

    /// Whether any entry is run, not only read.
    var hasSteps: Bool {
        steps.contains { $0.step != nil }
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

    /// The steps at `offsets` of `rows`, each with everything under it.
    func remove(atOffsets offsets: IndexSet) {
        let rows = rows
        for offset in offsets where rows.indices.contains(offset) {
            remove(rows[offset].id)
        }
    }

    /// Moves a step one place up or down among the steps beside it.
    func move(_ id: UUID, by offset: Int) {
        guard let index = steps.firstIndex(where: { $0.id == id }) else { return }
        let beside = steps.indices.filter { steps[$0].parentId == steps[index].parentId }
        guard let place = beside.firstIndex(of: index), beside.indices.contains(place + offset) else { return }
        steps.swapAt(index, beside[place + offset])
        write()
    }

    /// What is dropped on a step: a step of this Rule moves there, anything else is linked in its words.
    func drop(_ item: some LinkDataTransferable, on targetId: UUID) -> Bool {
        if item.isMove {
            guard item.module == .rule, item.itemId == ruleId, let entryId = item.entryId else { return false }
            let rows = rows
            guard let source = rows.firstIndex(where: { $0.id == entryId }),
                  let target = rows.firstIndex(where: { $0.id == targetId }), source != target else { return false }
            // Dragged down it takes the place after the row, dragged up the place before it.
            move(fromOffsets: [source], toOffset: source < target ? target + 1 : target)
            return true
        }
        guard var step = step(targetId) else { return false }
        step.text = step.text.isEmpty ? item.linkRepresentation : step.text + "\n" + item.linkRepresentation
        update(step)
        return true
    }

    /// Moves the step dragged in `rows` before the row at `destination`, with everything under it. It stays under its
    /// step where the new place allows that, else it goes under the step of the row it is put before.
    func move(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        var rest = rows
        guard rest.count == steps.count, let source = offsets.first, rest.indices.contains(source) else { return }
        let moved = rest[source]
        let end = rest[(source + 1)...].firstIndex { $0.depth <= moved.depth } ?? rest.endIndex
        guard destination < source || destination > end else { return }
        let block = Array(rest[source..<end])
        rest.removeSubrange(source..<end)
        let insertion = min(destination > source ? destination - block.count : destination, rest.count)

        let above = rest[..<insertion]
        let lowest = insertion < rest.count ? rest[insertion].depth : 0
        let highest = above.last.map { $0.depth + 1 } ?? 0
        func parent(atDepth depth: Int) -> UUID? {
            depth == 0 ? nil : above.last { $0.depth == depth - 1 }?.id
        }
        let current = moved.depth == 0 ? nil : moved.step.parentId
        let staysUnder = (lowest...max(lowest, highest)).contains { parent(atDepth: $0) == current }
        var first = block[0]
        first.step.parentId = staysUnder ? current : parent(atDepth: lowest)

        rest.insert(contentsOf: [first] + block.dropFirst(), at: insertion)
        steps = rest.map(\.step)
        write()
    }

    private func write() {
        save(steps, ruleId)
    }
}

#endif

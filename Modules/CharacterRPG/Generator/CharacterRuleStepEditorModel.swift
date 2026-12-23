// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import Observation

/// A Table an action line can name.
public struct CharacterRuleTableChoice: Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String

    public init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }
}

/// The action line being put together with pickers, instead of typing its syntax.
struct CharacterRuleLineDraft: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case pick, take, pool, choose, spread, add, set, formula

        var id: String { rawValue }
        var usesTable: Bool { self == .pick || self == .take || self == .pool }
    }

    var kind = Kind.pick
    /// The value the line is about.
    var name = ""
    var tableId: UUID?
    /// The points of a spread or pool, the amount of a bonus, or how many are chosen.
    var amount = 1
    /// The options of a choice, or the values of a spread or bonus, separated by commas or semicolons.
    var list = ""
    var minimum = 0
    var maximum = 8
    /// What `set` writes, or the expression of a formula.
    var value = ""
    var conditionName = ""
    var conditionValue = ""

    private var items: [String] {
        list.split(separator: list.contains(";") ? ";" : ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The line, `nil` while something it needs is missing.
    /// - Parameter table: the Table picked, for the kinds that use one.
    func line(table: CharacterRuleTableChoice?) -> String? {
        let name = name.trimmingCharacters(in: .whitespaces)
        let value = value.trimmingCharacters(in: .whitespaces)
        let link = table.map { LinkBuilder.markdown(name: $0.name, module: .table, itemId: $0.id) }
        let action: CharacterRuleAction.Kind
        switch kind {
        case .pick:
            guard !name.isEmpty, let link else { return nil }
            action = .pick(name: name, table: link)
        case .take:
            guard !name.isEmpty, let link else { return nil }
            action = .take(name: name, table: link)
        case .pool:
            guard amount > 0, let link else { return nil }
            action = .pool(total: amount, table: link)
        case .choose:
            guard !name.isEmpty, !items.isEmpty else { return nil }
            action = .choose(name: name, count: max(1, amount), options: items)
        case .spread:
            guard amount > 0, !items.isEmpty, minimum <= maximum else { return nil }
            action = .spread(total: amount, names: items, minimum: minimum, maximum: maximum)
        case .add:
            guard amount != 0, !items.isEmpty else { return nil }
            action = .add(amount: amount, names: items)
        case .set:
            guard !name.isEmpty, !value.isEmpty else { return nil }
            action = .set(name: name, value: value)
        case .formula:
            guard !name.isEmpty, !value.isEmpty else { return nil }
            action = .formula(name: name, expression: value)
        }
        let conditionName = conditionName.trimmingCharacters(in: .whitespaces)
        let conditionValue = conditionValue.trimmingCharacters(in: .whitespaces)
        let condition = conditionName.isEmpty || conditionValue.isEmpty
            ? nil : CharacterRuleAction.Condition(name: conditionName, value: conditionValue)
        return CharacterRuleAction(action, if: condition).line
    }
}

/// The action lines of the steps of one Rule, changed with pickers. Every change is written into the Rule at once.
@MainActor @Observable
final class CharacterRuleStepEditorModel {
    struct Step: Identifiable, Equatable {
        var id: UUID
        var title: String
        /// The words of the step, without its action lines.
        var words: String
        /// The action lines as written, also those that are not understood.
        var lines: [String]
    }

    init(
        ruleId: UUID, rule: @escaping @MainActor (UUID) -> CharacterCreationRule?,
        tables: [CharacterRuleTableChoice], save: @escaping @MainActor ([UUID: [String]], UUID) -> Void
    ) {
        self.ruleId = ruleId
        self.tables = tables
        self.save = save
        let loaded = rule(ruleId)
        ruleName = loaded?.name ?? ""
        steps = loaded?.steps.map { step in
            Step(
                id: step.id, title: step.title, words: CharacterRuleAction.words(of: step.text),
                lines: step.text.split(separator: "\n").map(String.init).filter(CharacterRuleAction.isActionLine)
            )
        } ?? []
    }

    let ruleName: String
    let tables: [CharacterRuleTableChoice]
    private(set) var steps: [Step]
    var draft = CharacterRuleLineDraft()
    /// The step a new line is being made for.
    var addingStepId: UUID?

    private let ruleId: UUID
    private let save: @MainActor ([UUID: [String]], UUID) -> Void

    var draftLine: String? {
        draft.line(table: tables.first { $0.id == draft.tableId })
    }

    func startAdding(to stepId: UUID) {
        draft = CharacterRuleLineDraft(tableId: tables.first?.id)
        addingStepId = stepId
    }

    func addDraft() {
        guard let stepId = addingStepId, let line = draftLine, let index = steps.firstIndex(where: { $0.id == stepId }) else { return }
        steps[index].lines.append(line)
        addingStepId = nil
        write(steps[index])
    }

    func remove(at offsets: IndexSet, from stepId: UUID) {
        guard let index = steps.firstIndex(where: { $0.id == stepId }) else { return }
        for offset in offsets.sorted(by: >) where steps[index].lines.indices.contains(offset) {
            steps[index].lines.remove(at: offset)
        }
        write(steps[index])
    }

    private func write(_ step: Step) {
        save([step.id: step.lines], ruleId)
    }
}

#endif

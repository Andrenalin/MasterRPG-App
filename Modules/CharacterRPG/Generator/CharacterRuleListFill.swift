// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import Observation

/// List Rules made from Tables ("New Rules from Tables…") and filled from one ("Fill from Table…"): one entry for each row,
/// linked to it, with the values the row writes as lines. A row whose first line says who may take it
/// ("KRI 4 (III), SPÄ 1 (III)") becomes the requirements of its entry.
enum CharacterRuleListFill {
    /// What a short class name of a Table stands for: the value of the Character and what it holds there.
    struct ClassName: Equatable, Identifiable {
        var short: String
        var valueName: String
        var value: String

        var id: String { short }
    }

    /// The short class names the rows write, each once, in their order.
    static func classNames(in rows: [CharacterRuleRun.Row]) -> [String] {
        var seen = Set<String>()
        return rows.flatMap(\.requirements).map(\.name).filter { seen.insert($0.lowercased()).inserted }
    }

    /// The entries the list gets: those of rows whose name no step of the Rule has yet.
    static func steps(
        rows: [CharacterRuleRun.Row], classes: [ClassName], columns: [CharacterRuleRowValues.Column] = [],
        existing: [CharacterCreationRule.Step]
    ) -> [CharacterCreationRule.Step] {
        let classes = Dictionary(classes.map { ($0.short.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set(existing.map { $0.title.withoutLink().lowercased() })
        return rows.compactMap { row in
            let name = row.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(name.lowercased()).inserted else { return nil }
            var requirements = row.requirements.map { requirement in
                let found = classes[requirement.name.lowercased()]
                return RuleStepRequirement(
                    name: found?.valueName ?? "", value: found?.value ?? requirement.name,
                    level: requirement.level, rank: requirement.maximumRank
                )
            }
            // "Akrobat 4 (III)": from a level on, for everybody.
            if requirements.isEmpty, row.level != nil || row.maximumRank != nil {
                requirements = [RuleStepRequirement(name: "", value: "", level: row.level ?? 1, rank: row.maximumRank ?? 1)]
            }
            let values = CharacterRuleRowValues.lines(of: CharacterRuleRowValues.values(in: row.content), columns: columns)
            let text = ([row.link].compactMap(\.self) + values).joined(separator: "\n")
            return CharacterCreationRule.Step(
                id: UUID(), title: name, text: text, step: RuleStep(kind: .listEntry, requirements: requirements)
            )
        }
    }
}

/// What the review needs of the other modules.
struct CharacterRuleListSteps {
    var table: @MainActor (CharacterRuleTableChoice) -> CharacterRuleTable?
    var rule: @MainActor (UUID) -> CharacterCreationRule?
    var save: @MainActor ([CharacterCreationRule.Step], UUID) -> Void
    /// The list Rules there are.
    var lists: @MainActor () -> [CharacterCreationRuleChoice] = { [] }
    /// Makes an empty list Rule of a name; `nil` when it could not be made.
    var create: @MainActor (String) -> UUID? = { _ in nil }
}

/// The review of "New Rules from Tables…" and "Fill from Table…": the Tables, the class names and the values of their rows.
@MainActor @Observable
final class CharacterRuleListFillModel {
    /// - Parameter ruleId: the list that is filled; `nil` to make a list for each chosen Table.
    init(ruleId: UUID?, tables: [CharacterRuleTableChoice], steps: CharacterRuleListSteps) {
        self.ruleId = ruleId
        self.tables = tables
        self.steps = steps
    }

    let tables: [CharacterRuleTableChoice]
    let ruleId: UUID?
    var classes: [CharacterRuleListFill.ClassName] = []
    var columns: [CharacterRuleRowValues.Column] = []
    /// How many entries the chosen Tables add, and to how many Rules.
    private(set) var entryCount = 0
    private(set) var ruleCount = 0

    private let steps: CharacterRuleListSteps
    private var chosen: [(table: CharacterRuleTableChoice, rows: [CharacterRuleRun.Row])] = []

    var selection: Set<UUID> = [] {
        didSet {
            guard selection != oldValue else { return }
            load()
        }
    }

    /// The one Table of "Fill from Table…".
    var tableId: UUID? {
        get { selection.first }
        set { selection = newValue.map { [$0] } ?? [] }
    }

    private func load() {
        // What was typed for a class or a value stays when another Table is chosen.
        let typedClasses = Dictionary(classes.map { ($0.short, $0) }, uniquingKeysWith: { first, _ in first })
        let typedColumns = Dictionary(columns.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        chosen = tables.filter { selection.contains($0.id) }.compactMap { choice in
            steps.table(choice).map { (choice, CharacterRuleRun.rows(of: $0)) }
        }
        let rows = chosen.flatMap(\.rows)
        let valueName = String(localized: "Class", bundle: .module)
        classes = CharacterRuleListFill.classNames(in: rows).map {
            typedClasses[$0] ?? CharacterRuleListFill.ClassName(short: $0, valueName: valueName, value: $0)
        }
        let values = chosen.map { entry in entry.rows.map { CharacterRuleRowValues.values(in: $0.content) } }
        columns = CharacterRuleRowValues.columns(of: values).map { column in
            guard let typed = typedColumns[column.id] else { return column }
            var column = column
            column.name = typed.name
            column.isOn = typed.isOn
            return column
        }
        let added = plans().map(\.added.count).filter { $0 > 0 }
        entryCount = added.reduce(0, +)
        ruleCount = added.count
    }

    /// One list per Rule that gets entries: that of the review, or for each name of the chosen Tables the list there is
    /// of that name, else a new one.
    private func plans() -> [(name: String, ruleId: UUID?, existing: [CharacterCreationRule.Step], added: [CharacterCreationRule.Step])] {
        var names: [String] = []
        var rows: [String: [CharacterRuleRun.Row]] = [:]
        for entry in chosen {
            let name = ruleId == nil ? entry.table.name : ""
            if rows[name] == nil { names.append(name) }
            rows[name, default: []] += entry.rows
        }
        let lists = ruleId == nil ? steps.lists() : []
        return names.map { name in
            let target = ruleId ?? lists.first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }?.id
            let existing = target.flatMap { steps.rule($0)?.steps } ?? []
            let added = CharacterRuleListFill.steps(
                rows: rows[name, default: []], classes: classes, columns: columns, existing: existing
            )
            return (name, target, existing, added)
        }
    }

    /// Adds the entries to the lists, after those they have.
    func fill() {
        for plan in plans() where !plan.added.isEmpty {
            // A list that is gone by now is not written over with the new entries alone.
            if let target = plan.ruleId, steps.rule(target) == nil { continue }
            guard let id = plan.ruleId ?? steps.create(plan.name) else { continue }
            steps.save(plan.existing + plan.added, id)
        }
    }
}

#endif

// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

/// Puts the run of one Character together from its Rules: the steps of the creation Rule, those of the level-up Rule once
/// for every level above 1, the rows of the Tables they link to, and the sheet the values go into.
enum CharacterRuleComposer {
    struct Composed {
        var run: CharacterRuleRun
        /// The entries of the blueprint the Rule names, when it has one.
        var blueprint: CharacterRuleSheet?
        /// The rows of the Tables, by their links.
        var rows: [String: [CharacterRuleRun.Row]]

        /// The entries of the Character of the run: those of the blueprint and what the steps add; without one those the
        /// steps give.
        var sheet: CharacterRuleSheet {
            CharacterRuleComposer.sheet(of: run, blueprint: blueprint, rows: rows)
        }
    }

    static func sheet(
        of run: CharacterRuleRun, blueprint: CharacterRuleSheet?, rows: [String: [CharacterRuleRun.Row]]
    ) -> CharacterRuleSheet {
        let fields = CharacterRuleSheet(items: run.items, tables: rows)
        return blueprint?.adding(missingFieldsOf: fields) ?? fields
    }

    /// The names a Rule gives the value that holds the level, in lower case.
    static let levelNames = ["level", "stufe"]

    /// The level of the Character of a run, and `values` with it in the values of the sheet that hold it, so an entry of the
    /// book's name shows the same. At level 1 a Rule may set a higher one of its own ("set Stufe = 2").
    static func leveled(_ values: [String: String], of sheet: CharacterRuleSheet, level: Int) -> (values: [String: String], level: Int) {
        let fields = sheet.fields.filter { $0.expression == nil && levelNames.contains($0.id) }
        var level = level
        if level == ValueModel.defaultLevel,
           let set = fields.lazy.compactMap({ values[$0.id].flatMap { Int($0) } }).first(where: ValueModel.levelRange.contains) {
            level = set
        }
        var values = values
        for field in fields {
            values[field.id] = String(level)
        }
        return (values, level)
    }

    /// - Parameter blueprint: the sheet of the Character a blueprint step names, `nil` when it is gone.
    static func compose(
        creation: CharacterCreationRule, levelUp: CharacterCreationRule?, level: Int, tables: [CharacterRuleTable],
        blueprint: (String) -> CharacterRuleSheet?
    ) -> Composed {
        let creationActions = CharacterRuleAction.actions(of: creation)
        let levelUpActions = levelUp.map(CharacterRuleAction.actions(of:)) ?? []
        let actions = CharacterRuleRun.actions(
            creation: creationActions, levelUp: levelUpActions, level: levelUp == nil ? 1 : level
        )
        let rows = Dictionary(
            tables.map { ($0.link, CharacterRuleRun.rows(of: $0)) }, uniquingKeysWith: { first, _ in first }
        )
        let link = creation.blueprintLink
        return Composed(run: CharacterRuleRun(actions: actions, tables: rows), blueprint: link.flatMap(blueprint), rows: rows)
    }
}

extension CharacterCreationRule {
    /// The link of the blueprint Character the Rule names.
    var blueprintLink: String? {
        steps.lazy.compactMap(\.step).first { $0.kind == .blueprint && !$0.expression.isEmpty }?.expression
    }

    /// The Rule has a step there is something to run with.
    var hasRunnableSteps: Bool {
        steps.contains { $0.step.map { $0.kind != .blueprint && $0.kind != .group } == true }
    }
}

#endif

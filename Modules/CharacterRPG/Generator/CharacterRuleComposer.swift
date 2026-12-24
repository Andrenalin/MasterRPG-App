// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// Puts the run of one Character together from its Rules: the lines of the creation Rule, those of the level-up Rule once
/// for every level above 1, the rows of the Tables they link to, and the sheet the values go into.
enum CharacterRuleComposer {
    struct Composed {
        var run: CharacterRuleRun
        var sheet: CharacterRuleSheet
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

    /// - Parameter blueprint: the sheet of the Character a `blueprint` line names, `nil` when it is gone.
    static func compose(
        creation: CharacterCreationRule, levelUp: CharacterCreationRule?, level: Int, tables: [CharacterRuleTable],
        blueprint: (String) -> CharacterRuleSheet?
    ) -> Composed {
        let creationActions = creation.steps.flatMap { CharacterRuleAction.actions(in: $0.text) }
        let levelUpActions = levelUp?.steps.flatMap { CharacterRuleAction.actions(in: $0.text) } ?? []
        let actions = CharacterRuleRun.actions(
            creation: creationActions, levelUp: levelUpActions, level: levelUp == nil ? 1 : level
        )
        let rows = Dictionary(
            tables.map { ($0.link, CharacterGeneratorModel.rows(of: $0)) }, uniquingKeysWith: { first, _ in first }
        )
        let fields = CharacterRuleSheet(actions: actions, tables: rows)
        let sheet = creationActions.compactMap { if case let .blueprint(link) = $0.kind { link } else { nil } }.first
            .flatMap(blueprint)?.adding(missingFieldsOf: fields) ?? fields
        return Composed(run: CharacterRuleRun(actions: actions, tables: rows), sheet: sheet)
    }
}

#endif

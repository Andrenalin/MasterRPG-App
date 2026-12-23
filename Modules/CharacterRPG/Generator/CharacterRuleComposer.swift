// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// Puts the run of one Character together from its Rules: the lines of the creation Rule, those of the level-up Rule once
/// for every level above 1, the rows of the Tables they link to, and the sheet the values go into.
enum CharacterRuleComposer {
    struct Composed {
        var run: CharacterRuleRun
        var sheet: CharacterRuleSheet
        /// The value that gets the level when the Rules have none of their own; `nil` at level 1 or when they do.
        var levelFieldId: String?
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
        var sheet = creationActions.compactMap { if case let .blueprint(link) = $0.kind { link } else { nil } }.first
            .flatMap(blueprint)?.adding(missingFieldsOf: fields) ?? fields

        var levelFieldId: String?
        if level > 1, !sheet.fields.contains(where: { ["level", "stufe"].contains($0.id) }) {
            let field = CharacterRuleSheet.Field(name: String(localized: "Level", bundle: .module), type: .number)
            sheet.fields.append(field)
            levelFieldId = field.id
        }
        return Composed(run: CharacterRuleRun(actions: actions, tables: rows), sheet: sheet, levelFieldId: levelFieldId)
    }
}

#endif

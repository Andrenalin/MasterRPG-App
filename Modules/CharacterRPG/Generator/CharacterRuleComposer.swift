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
        var sheet = (blueprint?.adding(missingFieldsOf: fields) ?? fields).adding(run.entryValues)
        sheet.groups = groups(of: run.actions)
        return sheet
    }

    /// The groups the `write` steps fill, each once.
    static func groups(of actions: [CharacterRuleAction]) -> [String] {
        var seen = Set<String>()
        func names(_ actions: [CharacterRuleAction]) -> [String] {
            actions.flatMap { action in
                (action.step.kind == .write ? [action.step.name] : []) + names(action.substeps)
            }
        }
        return names(actions).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// The names a Rule gives the level, in lower case. The level is the Character's own: no entry is made for it.
    static let levelNames = CharacterLevelLink.names

    /// The level of the Character of a run, and `values` with it under every name of the level. At level 1 a Rule may set a
    /// higher one of its own ("set Stufe = 2").
    static func leveled(_ values: [String: String], level: Int) -> (values: [String: String], level: Int) {
        var level = level
        if level == ValueModel.defaultLevel,
           let set = levelNames.lazy.compactMap({ values[$0].flatMap { Int($0) } })
            .first(where: { $0 != ValueModel.defaultLevel && ValueModel.levelRange.contains($0) }) {
            level = set
        }
        var values = values
        for name in levelNames {
            values[name] = String(level)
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
        let sheet = creation.blueprintLink.flatMap(blueprint)
        let pools = CharacterRuleRun(actions: [], tables: rows)
        let run = CharacterRuleRun(actions: actions, tables: rows, base: base(of: sheet, creation: creationActions, pools: pools))
        return Composed(run: run, blueprint: sheet, rows: rows)
    }

    /// The values a run starts from: those of the blueprint, so that bonuses and bought points come on top of them and
    /// conditions see them. What the creation Rule chooses, takes or spreads points on starts empty: there the Rule decides.
    private static func base(
        of blueprint: CharacterRuleSheet?, creation: [CharacterRuleAction], pools: CharacterRuleRun
    ) -> [String: String] {
        guard let blueprint else { return [:] }
        var decided: Set<String> = []
        func collect(_ actions: [CharacterRuleAction]) {
            for action in actions {
                switch action.step.kind {
                case .choice, .take: decided.insert(action.step.name.lowercased())
                case .spread: decided.formUnion(action.step.options.map { $0.lowercased() })
                case .pool:
                    // What a pool rolls is the whole value, within the limits of its row.
                    for table in action.step.tables {
                        decided.formUnion(pools.poolEntries(ofTable: table.link).map { $0.name.lowercased() })
                    }
                case .spend, .add, .set, .formula, .blueprint, .group, .listEntry, .write: break
                }
                collect(action.substeps)
            }
        }
        collect(creation)
        return Dictionary(
            blueprint.fields.compactMap { field in
                // A blueprint's entry of the level does not say which level is made.
                guard !decided.contains(field.id), !levelNames.contains(field.id), let start = field.start else { return nil }
                return (field.id, start)
            },
            uniquingKeysWith: { first, _ in first }
        )
    }
}

extension CharacterCreationRule {
    /// The link of the blueprint Character the Rule names.
    var blueprintLink: String? {
        steps.lazy.compactMap(\.step).first { $0.kind == .blueprint && !$0.expression.isEmpty }?.expression
    }

    /// The Rule has a step there is something to run with.
    var hasRunnableSteps: Bool {
        steps.contains { $0.step.map { $0.kind != .blueprint && $0.kind != .group && $0.kind != .listEntry } == true }
    }
}

#endif

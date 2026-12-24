// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import Observation

/// A Character as "Level Up" reads it.
struct CharacterLevelUpCharacter: Equatable {
    var id: UUID
    var name: String
    var level: Int
    /// The values of its entries and groups without what a formula calculates: the base of a number, by name in lower case.
    var values: [String: String] = [:]
    /// The names as the entries write them, by name in lower case.
    var names: [String: String] = [:]
    /// The names of the calculated entries: a level-up only adds on top of their formulas.
    var formulas: Set<String> = []
}

/// One value a level-up changes.
struct CharacterLevelUpChange: Equatable, Identifiable {
    var name: String
    var old: String
    var new: String
    /// `new` is an amount ("+2") added to the formula of a calculated value.
    var isAddition = false

    var id: String { name.lowercased() }
}

/// What "Level Up" saves.
struct CharacterLevelUpResult: Equatable {
    var characterId: UUID
    var level: Int
    var changes: [CharacterLevelUpChange]
}

/// The steps of "Level Up". The default steps use the real modules (see `CharacterRootModel.levelUpSteps`); tests replace
/// them.
struct CharacterLevelUpSteps {
    var rules: @MainActor () -> [CharacterCreationRuleChoice]
    var rule: @MainActor (UUID) -> CharacterCreationRule?
    var tables: @MainActor (CharacterCreationRule) -> [CharacterRuleTable]
    var allTables: @MainActor () -> [CharacterRuleTableChoice] = { [] }
    var saveActions: @MainActor ([UUID: [String]], UUID) -> Void = { _, _ in }
    var character: @MainActor (UUID) -> CharacterLevelUpCharacter?
    /// Saves the new values; `false` when the Character is gone.
    var apply: @MainActor (CharacterLevelUpResult) -> Bool
}

/// The screen of "Level Up" of a Character: a level-up Rule, its choices, and what changes. Nothing is saved before "Apply".
@MainActor @Observable
final class CharacterLevelUpModel: CharacterRunEditing {
    init(steps: CharacterLevelUpSteps) {
        self.steps = steps
    }

    var isPresented = false
    private(set) var character: CharacterLevelUpCharacter?
    private(set) var rules: [CharacterCreationRuleChoice] = []
    private(set) var ruleId: UUID?
    private(set) var run: CharacterRuleRun?
    /// The level the Character has now; the user may correct it before applying.
    private(set) var level = ValueModel.defaultLevel
    var failure: String?
    /// The steps of the Rule, while they are edited.
    var stepEditor: CharacterRuleStepEditorModel?

    private let steps: CharacterLevelUpSteps
    /// The names a Rule writes, for the values the Character has no entry for yet.
    private var ruleNames: [String: String] = [:]
    private var random = SystemRandomNumberGenerator()

    var newLevel: Int {
        min(level + 1, ValueModel.levelRange.upperBound)
    }

    /// The Rule has action lines: there is something to run.
    var hasActions: Bool {
        run?.actions.isEmpty == false
    }

    var canApply: Bool {
        hasActions && level < ValueModel.levelRange.upperBound
    }

    func begin(characterId: UUID) {
        guard !isPresented, let character = steps.character(characterId) else { return }
        self.character = character
        level = character.level
        rules = steps.rules()
        failure = nil
        isPresented = true
        choose(rules.contains { $0.id == ruleId } ? ruleId : rules.first?.id)
    }

    func choose(_ id: UUID?) {
        ruleId = id
        load()
    }

    func setLevel(_ newValue: Int) {
        let newValue = min(max(newValue, ValueModel.levelRange.lowerBound), ValueModel.levelRange.upperBound)
        guard newValue != level else { return }
        level = newValue
        load()
    }

    func editSteps() {
        guard let ruleId else { return }
        stepEditor = CharacterRuleStepEditorModel(ruleId: ruleId, rule: steps.rule, tables: steps.allTables(), save: steps.saveActions)
    }

    /// Reads the Rule again from the library and rolls anew.
    func load() {
        guard let character, let ruleId, let rule = steps.rule(ruleId) else {
            run = nil
            return
        }
        let actions = rule.steps.flatMap { CharacterRuleAction.actions(in: $0.text) }.compactMap { action -> CharacterRuleAction? in
            if case .blueprint = action.kind { return nil }
            var action = action
            // At least 2: what a level adds to what is there, also when the Character stands at the highest level.
            action.level = max(2, newLevel)
            return action
        }
        let rows = Dictionary(
            steps.tables(rule).map { ($0.link, CharacterGeneratorModel.rows(of: $0)) }, uniquingKeysWith: { first, _ in first }
        )
        ruleNames = Dictionary(
            CharacterRuleSheet(actions: actions, tables: rows).fields.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first }
        )
        // A condition of a line looks at the level that is reached.
        var base = character.values
        for name in CharacterRuleComposer.levelNames where base[name] != nil { base[name] = String(newLevel) }
        var new = CharacterRuleRun(actions: actions, tables: rows, base: base)
        new.rollAll(using: &random)
        run = new
    }

    /// What "Apply" would change, by name.
    var changes: [CharacterLevelUpChange] {
        guard let character, let run else { return [] }
        var values = run.values
        for name in CharacterRuleComposer.levelNames where values[name] != nil { values[name] = String(newLevel) }
        // A `set` gives a value, not an amount: a formula stays as it is.
        let set = Set(run.actions.compactMap { if case let .set(name, _) = $0.kind { name.lowercased() } else { nil } })
        return values.compactMap { key, new -> CharacterLevelUpChange? in
            let name = character.names[key] ?? ruleNames[key] ?? key
            if character.formulas.contains(key) {
                // The run starts a calculated value at nothing: what it holds is what the level adds.
                guard !set.contains(key), let amount = Int(new), amount != 0 else { return nil }
                return CharacterLevelUpChange(
                    name: name, old: "", new: amount > 0 ? "+\(amount)" : "\(amount)", isAddition: true
                )
            }
            let old = character.values[key] ?? ""
            guard new != old, character.values[key] != nil || (!new.isEmpty && new != "0") else { return nil }
            return CharacterLevelUpChange(name: name, old: old, new: new)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: - Roll and change

    func rollAll() {
        run?.rollAll(using: &random)
    }

    func roll(_ slotId: Int) {
        run?.setLocked(false, slot: slotId)
        run?.roll(slotId, using: &random)
    }

    func change(_ slotId: Int, to result: CharacterRuleRun.Result) {
        run?.change(slotId, to: result, using: &random)
    }

    func toggleLock(_ slotId: Int) {
        guard let isLocked = run?.locked.contains(slotId) else { return }
        run?.setLocked(!isLocked, slot: slotId)
    }

    // MARK: - Save

    func apply() {
        guard canApply, let character else { return }
        if steps.apply(CharacterLevelUpResult(characterId: character.id, level: newLevel, changes: changes)) {
            isPresented = false
        } else {
            failure = String(localized: "The character could not be saved.", bundle: .module)
        }
    }

    func close() {
        isPresented = false
    }
}

#endif

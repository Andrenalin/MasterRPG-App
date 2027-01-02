// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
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
    /// The Rules its entries link to: among them the one it was made with, which names its system.
    var ruleIds: Set<UUID> = []
}

/// One value a level-up changes.
struct CharacterLevelUpChange: Equatable, Identifiable {
    var name: String
    var old: String
    var new: String
    /// `new` is an amount ("+2") added to the formula of a calculated value.
    var isAddition = false
    /// The name a new entry gets, as a link to its Table entry.
    var link: String?
    /// The group of the Character a new entry goes into, when it has one by this name.
    var group: String?
    /// `new` is a calculation from values of the Character: the new entry links them.
    var isCalculated = false
    /// The die a new entry is rolled with; empty for none.
    var dice = ""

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
    /// The Rules Characters are made with.
    var creationRules: @MainActor () -> [CharacterCreationRuleChoice] = { [] }
    var rule: @MainActor (UUID) -> CharacterCreationRule?
    var tables: @MainActor (CharacterCreationRule) -> [CharacterRuleTable]
    var allTables: @MainActor () -> [CharacterRuleTableChoice] = { [] }
    var allLists: @MainActor () -> [CharacterRuleTableChoice] = { [] }
    var saveSteps: @MainActor ([CharacterCreationRule.Step], UUID) -> Void = { _, _ in }
    var availableModels: @MainActor () -> [AdventureWriterModel] = { AdventureWriterModel.available }
    var write: @MainActor (CharacterCreationRule, [CharacterRuleTable], AdventureWriterModel) async throws -> CharacterRuleReading = {
        try await CharacterRuleActionWriter.write($0, tables: $1, model: $2, isLevelUp: true)
    }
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
    private(set) var availableModels: [AdventureWriterModel] = []
    private(set) var isReading = false
    private var pickedModel: AdventureWriterModel?

    private let steps: CharacterLevelUpSteps
    /// The rows of the Tables of the Rule, by their links.
    private var rows: [String: [CharacterRuleRun.Row]] = [:]
    /// The value of the Character a short form of the Rules stands for ("kör" for "körper"), both in lower case.
    private var aliases: [String: String] = [:]
    private var random = SystemRandomNumberGenerator()
    private var task: Task<Void, Never>?

    var writerModel: AdventureWriterModel {
        get {
            if let pickedModel, availableModels.contains(pickedModel) { return pickedModel }
            return availableModels.contains(.privateCloud) ? .privateCloud : .onDevice
        }
        set { pickedModel = newValue }
    }

    var newLevel: Int {
        min(level + 1, ValueModel.levelRange.upperBound)
    }

    /// The Rule has steps: there is something to run.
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
        // Only the level-up Rules of the system the Character was made with.
        rules = steps.rules().ofSystem(of: steps.creationRules().first { character.ruleIds.contains($0.id) })
        availableModels = steps.availableModels()
        failure = nil
        // Nothing of the last level-up stays locked.
        run = nil
        isPresented = true
        choose(rules.contains { $0.id == ruleId } ? ruleId : rules.first?.id)
    }

    func choose(_ id: UUID?) {
        cancelReading()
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
        cancelReading()
        stepEditor = CharacterRuleStepEditorModel(
            ruleId: ruleId, rule: steps.rule, tables: steps.allTables(), lists: steps.allLists(), save: steps.saveSteps
        )
    }

    /// The model reads the level-up Rule into its steps.
    func readRule() {
        guard !isReading, let ruleId, let rule = steps.rule(ruleId) else { return }
        isReading = true
        failure = nil
        let tables = steps.tables(rule)
        let writer = writerModel
        task = Task { [weak self] in
            guard let write = self?.steps.write else { return }
            do {
                let reading = try await write(rule, tables, writer)
                guard let self, !Task.isCancelled else { return }
                steps.saveSteps(CharacterGeneratorModel.steps(applying: reading, to: rule), ruleId)
                isReading = false
                load()
                let failed = rule.steps.filter { reading.failedStepIds.contains($0.id) }.map(\.title)
                if !failed.isEmpty {
                    failure = String(localized: "These steps could not be read and kept their settings: \(failed.formatted(.list(type: .and)))", bundle: .module)
                }
            } catch {
                guard let self, !Task.isCancelled else { return }
                isReading = false
                if !(error is CancellationError) { failure = error.localizedDescription }
            }
        }
    }

    private func cancelReading() {
        task?.cancel()
        task = nil
        isReading = false
    }

    /// Reads the Rule again from the library and rolls anew.
    func load() {
        guard let character, let ruleId, let rule = steps.rule(ruleId) else {
            run = nil
            return
        }
        // At least 2: what a level adds to what is there, also when the Character stands at the highest level.
        let reached = max(2, newLevel)
        let actions = CharacterRuleAction.actions(of: rule).compactMap { action in
            action.step.kind == .blueprint ? nil : action.at(level: reached)
        }
        // The Rule the Character was made with names its classes: a level-up Rule restricts by them without choosing one.
        let creation = steps.creationRules().first { character.ruleIds.contains($0.id) }.flatMap { steps.rule($0.id) }
        let context = creation.map(CharacterRuleAction.actions(of:)) ?? []
        let tables = (creation.map(steps.tables) ?? []) + steps.tables(rule)
        rows = Dictionary(
            tables.map { ($0.link, CharacterRuleRun.rows(of: $0)) }, uniquingKeysWith: { first, _ in first }
        )
        // A condition of a step looks at the level that is reached.
        var base = character.values
        for name in CharacterRuleComposer.levelNames { base[name] = String(newLevel) }
        // A calculated entry is one the Character has: a list does not offer it as new.
        for name in character.formulas where base[name] == nil { base[name] = "" }
        let shortForms = Self.names(in: actions).filter {
            $0.count <= 4 && $0 == $0.uppercased() && character.names[$0.lowercased()] == nil
        }
        aliases = CharacterRuleSheet.fullNames(of: shortForms, among: Array(character.names.values))
            .mapValues { $0.lowercased() }
        for (short, full) in aliases { base[short] = base[full] }
        var new = CharacterRuleRun(actions: actions, tables: rows, base: base, context: context)
        if let run { new.keepLocks(of: run) }
        new.rollAll(using: &random)
        run = new
    }

    /// Every value the steps name.
    private static func names(in actions: [CharacterRuleAction]) -> [String] {
        actions.flatMap { action in
            let step = action.step
            let calculated = step.kind == .blueprint ? [] : CharacterRuleSheet.names(in: step.expression)
            return [step.name, step.countFrom, step.paidFrom] + step.options + step.costs.map(\.name)
                + step.conditions.map(\.name) + calculated + names(in: action.substeps)
        }
    }

    /// The names a Rule writes, for the values the Character has no entry for yet.
    private var ruleNames: [String: String] {
        guard let run else { return [:] }
        return Dictionary(
            CharacterRuleSheet(items: run.items, tables: rows).adding(run.entryValues).fields.map { ($0.id, $0.name) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// What "Apply" would change, by name.
    var changes: [CharacterLevelUpChange] {
        guard let character, let run else { return [] }
        var values = run.values
        // The level is the Character's own. Only an entry it already has for it is kept in step.
        for name in CharacterRuleComposer.levelNames { values[name] = character.values[name] == nil ? nil : String(newLevel) }
        // What the Rule wrote under a short form goes to the entry it stands for.
        for (short, full) in aliases {
            guard let value = values.removeValue(forKey: short), value != (character.values[full] ?? "") else { continue }
            values[full] = value
        }
        // A `set` gives a value, not an amount: a formula stays as it is.
        let set = Set(run.items.compactMap { item -> String? in
            guard item.action.step.kind == .set else { return nil }
            let name = item.action.step.name.lowercased()
            return aliases[name] ?? name
        })
        let ruleNames = ruleNames
        let entryValues = Dictionary(run.entryValues.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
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
            let entry = entryValues[key]
            // What a `write` step gives is added also when it is 0 or has no value.
            let isNewWritten = entry?.isWritten == true && character.values[key] == nil
            guard isNewWritten || (new != old && (character.values[key] != nil || (!new.isEmpty && new != "0"))) else { return nil }
            let isNew = character.values[key] == nil
            return CharacterLevelUpChange(
                name: name, old: old, new: new, link: entry?.link, group: entry?.list,
                isCalculated: isNew && entry?.expression != nil, dice: isNew ? entry?.dice ?? "" : ""
            )
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: - Roll and change

    func rollAll() {
        run?.rollAll(using: &random)
    }

    func editRun(_ edit: (inout CharacterRuleRun, inout SystemRandomNumberGenerator) -> Void) {
        guard run != nil else { return }
        edit(&run!, &random)
    }

    // MARK: - Save

    func apply() {
        // Not while the sheet closes: a second tap would add the amounts of the formulas again.
        guard isPresented, canApply, let character else { return }
        if steps.apply(CharacterLevelUpResult(characterId: character.id, level: newLevel, changes: changes)) {
            isPresented = false
        } else {
            failure = String(localized: "The character could not be saved.", bundle: .module)
        }
    }

    func close() {
        cancelReading()
        isPresented = false
    }
}

#endif

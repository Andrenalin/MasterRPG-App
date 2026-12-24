// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import Observation

/// The steps of "New Character from Rule". The default steps use the real modules (see
/// `CharacterRootModel.generatorSteps`); tests replace them.
struct CharacterGeneratorSteps {
    var rules: @MainActor () -> [CharacterCreationRuleChoice]
    var rule: @MainActor (UUID) -> CharacterCreationRule?
    /// The Tables the steps of a Rule link to.
    var tables: @MainActor (CharacterCreationRule) -> [CharacterRuleTable]
    var availableModels: @MainActor () -> [AdventureWriterModel] = { AdventureWriterModel.available }
    var write: @MainActor (CharacterCreationRule, [CharacterRuleTable], AdventureWriterModel, Bool) async throws -> CharacterRuleReading
    /// Writes the entries of a Rule.
    var saveSteps: @MainActor ([CharacterCreationRule.Step], UUID) -> Void
    /// The entries of the blueprint of a Rule, when it has one.
    var blueprint: @MainActor (String) -> CharacterRuleSheet?
    /// Saves the Character and returns its id.
    var create: @MainActor (CharacterGeneratorResult) async -> UUID?
    /// The Rules on raising a level.
    var levelUpRules: @MainActor () -> [CharacterCreationRuleChoice] = { [] }
    /// The Tables of the library, for the step editor.
    var allTables: @MainActor () -> [CharacterRuleTableChoice] = { [] }
    /// What a model prefers for a Character of a concept.
    var advise: @MainActor (CharacterAdvisor.Request, AdventureWriterModel) async throws -> CharacterAdvice = {
        try await CharacterAdvisor.advise($0, model: $1)
    }
}

/// What "Create" saves: the Character's name and values, and what it needs to make the blueprint of the Rule.
struct CharacterGeneratorResult: Equatable {
    var ruleId: UUID
    var ruleName: String
    var name: String
    var sheet: CharacterRuleSheet
    /// The values by the name of the field in lower case. Calculated ones are not written: the Character calculates them.
    var values: [String: String]
    /// What spreads and bought points add on top of calculated values, by name in lower case.
    var additions: [String: Int] = [:]
    /// The link of the blueprint the Rule names, if any.
    var blueprintLink: String?
    var level = ValueModel.defaultLevel
    /// What a model wrote about the Character; empty without one.
    var description = ""
    var tags: [String] = []
}

/// A screen that shows the choices of a run and changes them.
@MainActor
protocol CharacterRunEditing: AnyObject {
    func toggleLock(_ slotId: String)
    func roll(_ slotId: String)
    func change(_ slotId: String, to result: CharacterRuleRun.Result)
}

/// The screen of "New Character from Rule": the Rule, its steps, and the run that is shown until it is saved.
@MainActor @Observable
final class CharacterGeneratorModel: CharacterRunEditing {
    init(steps: CharacterGeneratorSteps) {
        self.steps = steps
    }

    var isPresented = false
    private(set) var rules: [CharacterCreationRuleChoice] = []
    private(set) var ruleId: UUID?
    private(set) var run: CharacterRuleRun?
    /// The entries of the blueprint of the Rule.
    private var blueprintSheet: CharacterRuleSheet?
    /// The rows of the Tables of the run.
    private var rows: [String: [CharacterRuleRun.Row]] = [:]
    private var blueprintLink: String?
    var name = ""
    private(set) var availableModels: [AdventureWriterModel] = []
    private var pickedModel: AdventureWriterModel?
    /// The Rule is being read into steps.
    private(set) var isReading = false
    private(set) var isCreating = false
    var failure: String?
    /// The Character that was made, for the screen to go to.
    private(set) var createdId: UUID?

    private(set) var levelUpRules: [CharacterCreationRuleChoice] = []
    private(set) var levelUpRuleId: UUID?
    private(set) var level = 1
    /// The level-up Rule has steps to run.
    private(set) var hasLevelUpSteps = true
    /// What kind of Character the model is to make.
    var concept = ""
    /// What the model said last about the Character.
    private(set) var advice: CharacterAdvice?
    private(set) var isAdvising = false
    private var adviceTask: Task<Void, Never>?

    private let steps: CharacterGeneratorSteps
    private var task: Task<Void, Never>?
    /// The read that runs: a cancelled one that still returns must not touch the state of the next.
    private var readId = UUID()
    private var random = SystemRandomNumberGenerator()

    var writerModel: AdventureWriterModel {
        get {
            if let pickedModel, availableModels.contains(pickedModel) { return pickedModel }
            return availableModels.contains(.privateCloud) ? .privateCloud : .onDevice
        }
        set { pickedModel = newValue }
    }

    /// The Rule has steps: there is something to run.
    var hasActions: Bool {
        run?.actions.contains { $0.step.kind != .blueprint } == true
    }

    /// The entries of the Character: those of the blueprint, else those the steps give.
    var sheet: CharacterRuleSheet {
        guard let run else { return CharacterRuleSheet(actions: []) }
        return CharacterRuleComposer.sheet(of: run, blueprint: blueprintSheet, rows: rows)
    }

    /// The values of the Character as it would be saved, the calculated ones included.
    var values: [String: String] {
        let sheet = sheet
        return sheet.values(from: leveled(sheet).values, additions: run?.additions ?? [:])
    }

    /// The values of the run and the level of the Character they give.
    private func leveled(_ sheet: CharacterRuleSheet) -> (values: [String: String], level: Int) {
        CharacterRuleComposer.leveled(run?.values ?? [:], of: sheet, level: level)
    }

    func begin() {
        guard !isPresented else { return }
        rules = steps.rules()
        levelUpRules = steps.levelUpRules()
        if !levelUpRules.contains(where: { $0.id == levelUpRuleId }) { levelUpRuleId = levelUpRules.first?.id }
        availableModels = steps.availableModels()
        createdId = nil
        failure = nil
        name = ""
        concept = ""
        isPresented = true
        choose(rules.contains { $0.id == ruleId } ? ruleId : rules.first?.id)
    }

    /// Shows the Rule with the id and rolls a Character, when the Rule has steps.
    func choose(_ id: UUID?) {
        cancelReading()
        ruleId = id
        load()
    }

    /// The steps of a Rule, while they are edited.
    var stepEditor: CharacterRuleStepEditorModel?

    func editSteps(of ruleId: UUID) {
        cancelReading()
        stepEditor = CharacterRuleStepEditorModel(ruleId: ruleId, rule: steps.rule, tables: steps.allTables(), save: steps.saveSteps)
    }

    /// The level-up Rule that raises the Character above level 1.
    func chooseLevelUp(_ id: UUID?) {
        levelUpRuleId = id
        load()
    }

    func setLevel(_ level: Int) {
        let level = min(max(level, 1), CharacterRuleAction.largestLevel)
        guard level != self.level else { return }
        self.level = level
        load()
    }

    /// Asks the model what fits the concept and takes it over where the Rules allow it. What is locked stays.
    func fitToConcept() {
        guard !isAdvising, hasActions, let run, let ruleId, let rule = rules.first(where: { $0.id == ruleId }) else { return }
        isAdvising = true
        failure = nil
        let request = CharacterAdvisor.request(for: run, ruleName: rule.name, concept: concept)
        let model = writerModel
        adviceTask = Task { [weak self] in
            guard let advise = self?.steps.advise else { return }
            do {
                let advice = try await advise(request, model)
                // A cancel means the run it was asked for is gone.
                guard let self, !Task.isCancelled else { return }
                self.run?.apply(advice, using: &random)
                self.advice = advice
                isAdvising = false
            } catch {
                guard let self, !Task.isCancelled else { return }
                isAdvising = false
                if !(error is CancellationError) { failure = error.localizedDescription }
            }
        }
    }

    /// The model request under way, for tests to wait for.
    func waitForAdvice() async {
        await adviceTask?.value
    }

    private func cancelAdvice() {
        adviceTask?.cancel()
        adviceTask = nil
        isAdvising = false
        advice = nil
    }

    private func cancelReading() {
        task?.cancel()
        task = nil
        readId = UUID()
        isReading = false
    }

    /// Reads the Rule again from the library and rolls anew.
    func load() {
        cancelAdvice()
        guard let ruleId, let rule = steps.rule(ruleId) else {
            run = nil
            blueprintSheet = nil
            blueprintLink = nil
            return
        }
        let levelUp = level > 1 ? levelUpRuleId.flatMap(steps.rule) : nil
        hasLevelUpSteps = levelUp.map(\.hasRunnableSteps) ?? true
        let tables = steps.tables(rule) + (levelUp.map(steps.tables) ?? [])
        var composed = CharacterRuleComposer.compose(
            creation: rule, levelUp: levelUp, level: level, tables: tables, blueprint: steps.blueprint
        )
        composed.run.rollAll(using: &random)
        run = composed.run
        blueprintSheet = composed.blueprint
        blueprintLink = rule.blueprintLink
        rows = composed.rows
    }

    /// The model reads a Rule into its steps, which are written into the Rule. Without an id, the creation Rule.
    func readRule(_ id: UUID? = nil, isLevelUp: Bool = false) {
        guard !isReading, let readRuleId = id ?? ruleId, let rule = steps.rule(readRuleId) else { return }
        isReading = true
        failure = nil
        let tables = steps.tables(rule)
        let writer = writerModel
        let id = UUID()
        readId = id
        task = Task { [weak self] in
            guard let write = self?.steps.write else { return }
            do {
                let reading = try await write(rule, tables, writer, isLevelUp)
                guard let self, !Task.isCancelled, readId == id else { return }
                steps.saveSteps(Self.steps(applying: reading, to: rule), readRuleId)
                isReading = false
                load()
                let failed = rule.steps.filter { reading.failedStepIds.contains($0.id) }.map(\.title)
                if !failed.isEmpty {
                    failure = String(localized: "These steps could not be read and kept their settings: \(failed.formatted(.list(type: .and)))", bundle: .module)
                }
            } catch {
                guard let self, readId == id else { return }
                isReading = false
                if !(error is CancellationError) { failure = error.localizedDescription }
            }
        }
    }

    /// The entries of `rule` with what a read gave: an entry gets its step, or, with several, sub-entries with one each. An
    /// entry the model failed on keeps what it has; one that had no step yet still gets the bonuses the code wrote for it.
    nonisolated static func steps(
        applying reading: CharacterRuleReading, to rule: CharacterCreationRule
    ) -> [CharacterCreationRule.Step] {
        var result = rule.steps
        for entry in rule.steps {
            let new = reading.steps[entry.id] ?? []
            let below = result.filter { $0.parentId == entry.id }
            let hasSteps = entry.step != nil || below.contains { $0.step != nil }
            if new.isEmpty, reading.failedStepIds.contains(entry.id) || !hasSteps { continue }
            if reading.failedStepIds.contains(entry.id), hasSteps { continue }
            // Sub-entries without words that a read or a migration made give way to the new ones.
            let parents = Set(result.compactMap(\.parentId))
            result.removeAll { $0.parentId == entry.id && $0.step != nil && $0.text.isEmpty && !parents.contains($0.id) }
            guard let place = result.firstIndex(where: { $0.id == entry.id }) else { continue }
            // A blueprint stays: the Character it names is the pattern.
            let keepsStep = entry.step?.kind == .blueprint
            if new.count == 1, !keepsStep {
                result[place].step = new[0]
                continue
            }
            if !keepsStep { result[place].step = nil }
            let added = new.map { step in
                CharacterCreationRule.Step(id: UUID(), title: step.title, text: "", step: step, parentId: entry.id)
            }
            result.insert(contentsOf: added, at: place + 1)
        }
        return result
    }

    // MARK: - Roll and change

    func rollAll() {
        run?.rollAll(using: &random)
    }

    func roll(_ slotId: String) {
        run?.setLocked(false, slot: slotId)
        run?.roll(slotId, using: &random)
    }

    func change(_ slotId: String, to result: CharacterRuleRun.Result) {
        run?.change(slotId, to: result, using: &random)
    }

    func toggleLock(_ slotId: String) {
        guard let isLocked = run?.locked.contains(slotId) else { return }
        run?.setLocked(!isLocked, slot: slotId)
    }

    /// The name until the user types one: what was chosen first ("Elf Zauberwirker").
    var suggestedName: String {
        guard let run else { return "" }
        let chosen = run.activeSlots.compactMap { slot in
            if case let .choice(options) = run.results[slot.id] { options.first } else { nil }
        }
        return chosen.prefix(2).joined(separator: " ")
    }

    // MARK: - Save

    func create() {
        guard !isCreating, hasActions, let run, let ruleId, let rule = rules.first(where: { $0.id == ruleId }) else { return }
        isCreating = true
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let sheet = sheet
        let result = CharacterGeneratorResult(
            ruleId: ruleId,
            ruleName: rule.name,
            name: !typed.isEmpty ? typed : advice.flatMap { $0.name.isEmpty ? nil : $0.name } ?? suggestedName,
            sheet: sheet,
            values: values,
            additions: run.additions,
            blueprintLink: blueprintLink,
            level: leveled(sheet).level,
            description: advice?.description ?? "",
            tags: advice?.tags ?? []
        )
        Task { [weak self] in
            guard let create = self?.steps.create else { return }
            let id = await create(result)
            guard let self else { return }
            isCreating = false
            if let id {
                createdId = id
                isPresented = false
            } else {
                failure = String(localized: "The character could not be created.", bundle: .module)
            }
        }
    }

    /// Not while the Character is saved: it would be made all the same.
    func close() {
        guard !isCreating else { return }
        cancelReading()
        isPresented = false
    }
}

#endif

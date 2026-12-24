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
    var write: @MainActor (CharacterCreationRule, [CharacterRuleTable], AdventureWriterModel) async throws -> CharacterRuleReading
    /// Writes the action lines into the steps of the Rule.
    var saveActions: @MainActor ([UUID: [String]], UUID) -> Void
    /// The entries of the blueprint of a Rule, when it has one.
    var blueprint: @MainActor (String) -> CharacterRuleSheet?
    /// Saves the Character and returns its id.
    var create: @MainActor (CharacterGeneratorResult) async -> UUID?
    /// The Rules on raising a level.
    var levelUpRules: @MainActor () -> [CharacterCreationRuleChoice] = { [] }
    /// The Tables of the library, for the lines the step editor makes.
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
    func toggleLock(_ slotId: Int)
    func roll(_ slotId: Int)
    func change(_ slotId: Int, to result: CharacterRuleRun.Result)
}

/// The screen of "New Character from Rule": the Rule, its action lines, and the run that is shown until it is saved.
@MainActor @Observable
final class CharacterGeneratorModel: CharacterRunEditing {
    init(steps: CharacterGeneratorSteps) {
        self.steps = steps
    }

    var isPresented = false
    private(set) var rules: [CharacterCreationRuleChoice] = []
    private(set) var ruleId: UUID?
    private(set) var run: CharacterRuleRun?
    /// The entries of the Character: those of the blueprint, else those the actions give.
    private(set) var sheet = CharacterRuleSheet(actions: [])
    var name = ""
    private(set) var availableModels: [AdventureWriterModel] = []
    private var pickedModel: AdventureWriterModel?
    /// The Rule is being read into actions.
    private(set) var isReading = false
    private(set) var isCreating = false
    var failure: String?
    /// The Character that was made, for the screen to go to.
    private(set) var createdId: UUID?

    private(set) var levelUpRules: [CharacterCreationRuleChoice] = []
    private(set) var levelUpRuleId: UUID?
    private(set) var level = 1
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

    /// The Rule has been read: there is something to run.
    var hasActions: Bool {
        run?.actions.contains { if case .blueprint = $0.kind { false } else { true } } == true
    }

    /// The values of the Character as it would be saved, the calculated ones included.
    var values: [String: String] {
        sheet.values(from: leveled.values)
    }

    /// The values of the run and the level of the Character they give.
    private var leveled: (values: [String: String], level: Int) {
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

    /// Shows the Rule with the id and rolls a Character, when the Rule has its actions.
    func choose(_ id: UUID?) {
        cancelReading()
        ruleId = id
        load()
    }

    /// The steps of a Rule, while they are edited.
    var stepEditor: CharacterRuleStepEditorModel?

    func editSteps(of ruleId: UUID) {
        cancelReading()
        stepEditor = CharacterRuleStepEditorModel(ruleId: ruleId, rule: steps.rule, tables: steps.allTables(), save: steps.saveActions)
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
            sheet = CharacterRuleSheet(actions: [])
            return
        }
        let levelUp = level > 1 ? levelUpRuleId.flatMap(steps.rule) : nil
        let tables = steps.tables(rule) + (levelUp.map(steps.tables) ?? [])
        var composed = CharacterRuleComposer.compose(
            creation: rule, levelUp: levelUp, level: level, tables: tables, blueprint: steps.blueprint
        )
        composed.run.rollAll(using: &random)
        run = composed.run
        sheet = composed.sheet
    }

    /// The model reads the Rule into its action lines, which are written into the Rule.
    func readRule() {
        guard !isReading, let ruleId, let rule = steps.rule(ruleId) else { return }
        isReading = true
        failure = nil
        let tables = steps.tables(rule)
        let writer = writerModel
        let id = UUID()
        readId = id
        task = Task { [weak self] in
            guard let write = self?.steps.write else { return }
            do {
                let reading = try await write(rule, tables, writer)
                guard let self, !Task.isCancelled, readId == id else { return }
                steps.saveActions(Self.lines(of: reading, for: rule), ruleId)
                isReading = false
                load()
                let failed = rule.steps.filter { reading.failedStepIds.contains($0.id) }.map(\.title)
                if !failed.isEmpty {
                    failure = String(localized: "These steps could not be read and kept their action lines: \(failed.formatted(.list(type: .and)))", bundle: .module)
                }
            } catch {
                guard let self, readId == id else { return }
                isReading = false
                if !(error is CancellationError) { failure = error.localizedDescription }
            }
        }
    }

    /// The action lines a read gives each step. A step the model failed on is not in them, so it keeps what it has; one
    /// that has no action lines yet still gets the bonuses the code wrote for it.
    nonisolated static func lines(of reading: CharacterRuleReading, for rule: CharacterCreationRule) -> [UUID: [String]] {
        var lines: [UUID: [String]] = [:]
        for step in rule.steps {
            let old = CharacterRuleAction.actions(in: step.text)
            let new = reading.actions[step.id] ?? []
            if reading.failedStepIds.contains(step.id), new.isEmpty || step.text.split(separator: "\n").contains(where: CharacterRuleAction.isActionLine) {
                continue
            }
            // A blueprint line is kept: the Character it names stays the pattern.
            let kept = old.filter { if case .blueprint = $0.kind { true } else { false } }
            lines[step.id] = (kept + new).map(\.line)
        }
        return lines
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
        let result = CharacterGeneratorResult(
            ruleId: ruleId,
            ruleName: rule.name,
            name: !typed.isEmpty ? typed : advice.flatMap { $0.name.isEmpty ? nil : $0.name } ?? suggestedName,
            sheet: sheet,
            values: values,
            blueprintLink: run.actions.compactMap { if case let .blueprint(link) = $0.kind { link } else { nil } }.first,
            level: leveled.level,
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

    /// A dice table's entries are named by their rolls and hold the result; a list's entries are named by what they are.
    nonisolated static func rows(of table: CharacterRuleTable) -> [CharacterRuleRun.Row] {
        let rolls = table.rows.map { row in
            row.name.wholeMatch(of: #/\s*(\d+)(?:\s*[-–]\s*(\d+))?\s*/#).map { match in
                // A die has no more faces than this; a longer number is not one.
                let low = min(Int(match.1) ?? 0, CharacterRuleAction.largestNumber)
                let high = min(match.2.flatMap { Int($0) } ?? low, CharacterRuleAction.largestNumber)
                return max(1, high - low + 1)
            }
        }
        if !rolls.isEmpty, rolls.allSatisfy({ $0 != nil }) {
            return zip(table.rows, rolls).map { CharacterRuleRun.Row(value: $0.content, weight: $1 ?? 1) }
        }
        return table.rows.map { CharacterRuleRun.Row(value: $0.name, name: $0.name, limits: limits(in: $0.content)) }
    }

    /// The limits a row of a point pool gives its value: "4-8" anywhere in its text.
    nonisolated static func limits(in text: String) -> ClosedRange<Int>? {
        guard let match = text.firstMatch(of: #/(\d+)\s*[-–]\s*(\d+)/#),
              let low = Int(match.1), let high = Int(match.2), low <= high, high <= CharacterRuleAction.largestNumber else { return nil }
        return low...high
    }
}

#endif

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
    /// The list Rules, for the step editor.
    var allLists: @MainActor () -> [CharacterRuleTableChoice] = { [] }
    /// The groups of a character sheet among the PDFs, with the names of their values.
    var sheetLayout: @MainActor (UUID) async throws -> CharacterTemplate = { _ in CharacterTemplate(sections: []) }
    /// What a model prefers for a Character of a concept.
    var advise: @MainActor (CharacterAdvisor.Request, AdventureWriterModel) async throws -> CharacterAdvice = {
        try await CharacterAdvisor.advise($0, model: $1)
    }
    /// The name, story and tags a model gives a finished Character.
    var tell: @MainActor (CharacterStoryWriter.Request, AdventureWriterModel) async throws -> CharacterStory = {
        try await CharacterStoryWriter.write($0, model: $1)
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
    /// Changes the run with the dice of the screen; does nothing without a run.
    func editRun(_ edit: (inout CharacterRuleRun, inout SystemRandomNumberGenerator) -> Void)
}

extension CharacterRunEditing {
    /// Rolls the slot again, also one that was held.
    func roll(_ slotId: String) {
        editRun { run, random in
            run.setLocked(false, slot: slotId)
            run.roll(slotId, using: &random)
        }
    }

    func change(_ slotId: String, to result: CharacterRuleRun.Result) {
        editRun { run, random in run.change(slotId, to: result, using: &random) }
    }

    func toggleLock(_ slotId: String) {
        editRun { run, _ in run.setLocked(!run.locked.contains(slotId), slot: slotId) }
    }

    func setIgnoresPrices(_ ignores: Bool) {
        editRun { run, random in run.setIgnoresPrices(ignores, using: &random) }
    }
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
    /// The background story, the model's or typed.
    var story = ""
    /// What a model last wrote into `story`: that goes with the run it was about, typed words stay.
    private var writtenStory = ""
    /// Why the last run of the model on its own gave nothing; the dice's Character stays.
    private(set) var writingNote: String?
    private(set) var availableModels: [AdventureWriterModel] = []
    private var pickedModel: AdventureWriterModel?
    /// "No AI" was picked.
    private var usesNoModel = false
    /// The names without a model, rolled anew with every roll of everything.
    private var rolledNames: [CharacterFantasyNames.Gender: String] = [:]
    /// The language of the Rule, for what the model writes.
    private var ruleLanguage: String?
    /// The Rule is being read into steps.
    private(set) var isReading = false
    private(set) var isCreating = false
    /// The character sheet the values are grouped like, for a Rule without a Blueprint.
    private(set) var sheetName = ""
    private(set) var isReadingSheet = false
    private var sheetLayout: CharacterTemplate?
    private var sheetTask: Task<Void, Never>?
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

    /// The model that writes; `nil` for "No AI" and where there is none: the dice and the name lists alone.
    var writerModel: AdventureWriterModel? {
        get {
            guard !usesNoModel else { return nil }
            if let pickedModel, availableModels.contains(pickedModel) { return pickedModel }
            return availableModels.contains(.privateCloud) ? .privateCloud : availableModels.first
        }
        set {
            guard newValue != writerModel else { return }
            usesNoModel = newValue == nil
            if let newValue { pickedModel = newValue }
            write(showsFailure: false)
        }
    }

    /// The Rule has steps: there is something to run.
    var hasActions: Bool {
        run?.actions.contains { $0.step.kind != .blueprint } == true
    }

    /// The entries of the Character: those of the blueprint, else those the steps give.
    var sheet: CharacterRuleSheet {
        guard let run else { return CharacterRuleSheet(actions: []) }
        let sheet = CharacterRuleComposer.sheet(of: run, blueprint: blueprintSheet, rows: rows)
        guard takesSheet, let sheetLayout else { return sheet }
        return sheet.grouped(like: sheetLayout)
    }

    /// Only a Rule without a Blueprint is grouped like a character sheet: a Blueprint has its own groups.
    var takesSheet: Bool {
        hasActions && blueprintSheet == nil
    }

    /// Groups the values like the character sheet `pdfId`.
    func chooseSheet(_ pdfId: UUID, named name: String) {
        sheetTask?.cancel()
        isReadingSheet = true
        sheetTask = Task { [weak self] in
            guard let read = self?.steps.sheetLayout else { return }
            do {
                let layout = try await read(pdfId)
                guard let self, !Task.isCancelled else { return }
                isReadingSheet = false
                if layout.sections.allSatisfy(\.title.isEmpty) {
                    failure = String(localized: "No groups could be read from this character sheet.", bundle: .module)
                } else {
                    sheetLayout = layout
                    sheetName = name
                }
            } catch {
                guard let self, !Task.isCancelled else { return }
                isReadingSheet = false
                if !(error is CancellationError) { failure = error.localizedDescription }
            }
        }
    }

    /// The character sheet under way, for tests to wait for.
    func waitForSheet() async {
        await sheetTask?.value
    }

    /// The values of the Character as it would be saved, the calculated ones included.
    var values: [String: String] {
        sheet.values(from: leveled.values, additions: run?.additions ?? [:])
    }

    /// The values of the run and the level of the Character they give.
    private var leveled: (values: [String: String], level: Int) {
        CharacterRuleComposer.leveled(run?.values ?? [:], level: level)
    }

    func begin() {
        guard !isPresented else { return }
        rules = steps.rules()
        availableModels = steps.availableModels()
        createdId = nil
        failure = nil
        name = ""
        concept = ""
        story = ""
        // A new Character: nothing of the last one stays locked.
        run = nil
        isPresented = true
        choose(rules.contains { $0.id == ruleId } ? ruleId : rules.first?.id)
    }

    /// Shows the Rule with the id and rolls a Character, when the Rule has steps.
    func choose(_ id: UUID?) {
        cancelReading()
        ruleId = id
        // Only the level-up Rules of the same system raise its Characters.
        levelUpRules = steps.levelUpRules().ofSystem(of: rules.first { $0.id == id })
        if !levelUpRules.contains(where: { $0.id == levelUpRuleId }) { levelUpRuleId = levelUpRules.first?.id }
        // Without one the level cannot be chosen.
        if levelUpRules.isEmpty { level = 1 }
        load()
    }

    /// The steps of a Rule, while they are edited.
    var stepEditor: CharacterRuleStepEditorModel?

    func editSteps(of ruleId: UUID) {
        cancelReading()
        stepEditor = CharacterRuleStepEditorModel(
            ruleId: ruleId, rule: steps.rule, tables: steps.allTables(), lists: steps.allLists(), save: steps.saveSteps
        )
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

    /// The model's turn on the Character the dice made, on request. What is locked stays.
    func fitToConcept() {
        guard !isAdvising else { return }
        write(showsFailure: true)
    }

    /// With a concept the model picks what fits it. The points are then spread toward what the choices need, and the model
    /// writes name, story and tags of the Character as it stands. Without a concept the dice have decided who it is.
    /// - Parameter showsFailure: `true` when the user asked for it; else a failure is only noted on the screen.
    private func write(showsFailure: Bool) {
        cancelAdvice()
        guard let model = writerModel, hasActions, let run, let ruleId,
              let rule = rules.first(where: { $0.id == ruleId }) else { return }
        isAdvising = true
        failure = nil
        let concept = concept.trimmingCharacters(in: .whitespacesAndNewlines)
        let advise = steps.advise
        let tell = steps.tell
        let request = CharacterAdvisor.request(for: run, ruleName: rule.name, concept: concept)
        adviceTask = Task { [weak self] in
            var advice = CharacterAdvice()
            var problem: String?
            if !concept.isEmpty {
                do {
                    advice = try await advise(request, model)
                } catch is CancellationError {
                    return
                } catch {
                    problem = error.localizedDescription
                }
            }
            // A cancel means the run it was asked for is gone.
            guard !Task.isCancelled, let storyRequest = self?.balance(advice, concept: concept) else { return }
            do {
                let story = try await tell(storyRequest, model)
                advice.name = story.name
                advice.description = story.description
                advice.tags = story.tags
            } catch is CancellationError {
                return
            } catch {
                problem = error.localizedDescription
            }
            guard !Task.isCancelled else { return }
            self?.finishWriting(advice, problem: problem, showsFailure: showsFailure)
        }
    }

    /// Spreads the points as the choices and the model's weights ask, and says what is to be told about the result.
    private func balance(_ advice: CharacterAdvice, concept: String) -> CharacterStoryWriter.Request? {
        guard var run else { return nil }
        run.applyBalanced(advice, sheet: sheet, using: &random)
        self.run = run
        return CharacterStoryWriter.request(
            for: run, values: values, concept: concept, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            language: ruleLanguage, using: &random
        )
    }

    private func finishWriting(_ advice: CharacterAdvice, problem: String?, showsFailure: Bool) {
        self.advice = advice
        // A story that was typed, also while the model wrote, is not overwritten.
        if story.isEmpty || story == writtenStory {
            story = advice.description
            writtenStory = advice.description
        }
        isAdvising = false
        if showsFailure {
            failure = problem
        } else {
            writingNote = problem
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
        writingNote = nil
        if story == writtenStory { story = "" }
        writtenStory = ""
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
        if let run { composed.run.keepLocks(of: run) }
        composed.run.rollAll(using: &random)
        run = composed.run
        blueprintSheet = composed.blueprint
        blueprintLink = rule.blueprintLink
        rows = composed.rows
        ruleLanguage = CharacterStoryWriter.language(of: rule)
        rollNames()
        write(showsFailure: false)
    }

    /// The model reads a Rule into its steps, which are written into the Rule. Without an id, the creation Rule.
    func readRule(_ id: UUID? = nil, isLevelUp: Bool = false) {
        guard !isReading, let readRuleId = id ?? ruleId, let rule = steps.rule(readRuleId) else { return }
        isReading = true
        failure = nil
        let tables = steps.tables(rule)
        guard let writer = writerModel else {
            isReading = false
            return
        }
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
            // An entry without words was not read: a step made by hand stays.
            if new.isEmpty, reading.failedStepIds.contains(entry.id) || !hasSteps || entry.text.isEmpty { continue }
            if reading.failedStepIds.contains(entry.id), hasSteps { continue }
            // Sub-entries without words that a read or a migration made give way to the new ones.
            let parents = Set(result.compactMap(\.parentId))
            result.removeAll { $0.parentId == entry.id && $0.step != nil && $0.text.isEmpty && !parents.contains($0.id) }
            guard let place = result.firstIndex(where: { $0.id == entry.id }) else { continue }
            // A blueprint stays: the Character it names is the pattern. So does an entry of a list.
            let keepsStep = entry.step?.kind == .blueprint || entry.step?.kind == .listEntry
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
        cancelAdvice()
        run?.rollAll(using: &random)
        rollNames()
        write(showsFailure: false)
    }

    func editRun(_ edit: (inout CharacterRuleRun, inout SystemRandomNumberGenerator) -> Void) {
        guard run != nil else { return }
        edit(&run!, &random)
    }

    /// The name until the user types one: the model's, else one from the name lists that fits the chosen gender.
    var suggestedName: String {
        guard let run else { return "" }
        if let name = advice?.name, !name.isEmpty { return name }
        return rolledNames[.init(values: run.values)] ?? ""
    }

    /// A name for each gender, so that changing the gender shows another one and changing it back the first.
    private func rollNames() {
        for gender in CharacterFantasyNames.Gender.allCases {
            rolledNames[gender] = CharacterFantasyNames.random(gender, using: &random)
        }
    }

    // MARK: - Save

    func create() {
        guard !isCreating, !isReadingSheet, hasActions, let run, let ruleId,
              let rule = rules.first(where: { $0.id == ruleId }) else { return }
        isCreating = true
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let sheet = sheet
        let result = CharacterGeneratorResult(
            ruleId: ruleId,
            ruleName: rule.name,
            name: typed.isEmpty ? suggestedName : typed,
            sheet: sheet,
            values: values,
            additions: run.additions,
            blueprintLink: blueprintLink,
            level: leveled.level,
            description: story.trimmingCharacters(in: .whitespacesAndNewlines),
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
        cancelAdvice()
        sheetTask?.cancel()
        isReadingSheet = false
        isPresented = false
    }
}

#endif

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
}

/// The screen of "New Character from Rule": the Rule, its action lines, and the run that is shown until it is saved.
@MainActor @Observable
final class CharacterGeneratorModel {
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
        sheet.values(from: run?.values ?? [:])
    }

    func begin() {
        guard !isPresented else { return }
        rules = steps.rules()
        availableModels = steps.availableModels()
        createdId = nil
        failure = nil
        name = ""
        isPresented = true
        choose(rules.contains { $0.id == ruleId } ? ruleId : rules.first?.id)
    }

    /// Shows the Rule with the id and rolls a Character, when the Rule has its actions.
    func choose(_ id: UUID?) {
        cancelReading()
        ruleId = id
        load()
    }

    private func cancelReading() {
        task?.cancel()
        task = nil
        readId = UUID()
        isReading = false
    }

    /// Reads the Rule again from the library and rolls anew.
    func load() {
        guard let ruleId, let rule = steps.rule(ruleId) else {
            run = nil
            sheet = CharacterRuleSheet(actions: [])
            return
        }
        let actions = rule.steps.flatMap { CharacterRuleAction.actions(in: $0.text) }
        let tables = Dictionary(steps.tables(rule).map { ($0.link, Self.rows(of: $0)) }, uniquingKeysWith: { first, _ in first })
        var run = CharacterRuleRun(actions: actions, tables: tables)
        run.rollAll(using: &random)
        self.run = run
        let fields = CharacterRuleSheet(actions: actions)
        sheet = actions.compactMap { if case let .blueprint(link) = $0.kind { link } else { nil } }.first
            .flatMap(steps.blueprint)?.adding(missingFieldsOf: fields) ?? fields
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
            name: typed.isEmpty ? suggestedName : typed,
            sheet: sheet,
            values: sheet.values(from: run.values),
            blueprintLink: run.actions.compactMap { if case let .blueprint(link) = $0.kind { link } else { nil } }.first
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
        return table.rows.map { CharacterRuleRun.Row(value: $0.name) }
    }
}

#endif

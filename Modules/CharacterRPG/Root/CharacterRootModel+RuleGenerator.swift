// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
import os.log
import TableRPG

extension CharacterRootModel {
    /// The real modules behind "New Character from Rule"; `nil` while no module hands in the Rules.
    @MainActor
    var generatorSteps: CharacterGeneratorSteps? {
        guard ruleProvider != nil else { return nil }
        return CharacterGeneratorSteps(
            rules: { [weak self] in self?.ruleProvider?.creationRules() ?? [] },
            rule: { [weak self] id in self?.ruleProvider?.creationRule(id) },
            tables: { [weak self] rule in self?.ruleTables(of: rule) ?? [] },
            write: { rule, tables, model in try await CharacterRuleActionWriter.write(rule, tables: tables, model: model) },
            saveActions: { [weak self] lines, ruleId in self?.ruleProvider?.saveActionLines(lines, ruleId: ruleId) },
            blueprint: { [weak self] link in self?.blueprintSheet(of: link) },
            create: { [weak self] result in await self?.createCharacter(from: result) },
            levelUpRules: { [weak self] in self?.ruleProvider?.levelUpRules() ?? [] },
            allTables: { [weak self] in self?.tableChoices() ?? [] }
        )
    }

    /// The Tables of the library, by name.
    @MainActor
    func tableChoices() -> [CharacterRuleTableChoice] {
        tableRoot.itemControllable.itemDataModel.items
            .compactMap { tableRoot.itemControllable.itemSync(for: $0) as? TableModel }
            .filter { !$0.isFolder && !$0.isHidden }
            .map { CharacterRuleTableChoice(id: $0.id, name: $0.name) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The Rules a Character can be made with, and those that raise its level.
    @MainActor
    public func characterRuleChoices() -> (creation: [CharacterCreationRuleChoice], levelUp: [CharacterCreationRuleChoice]) {
        (ruleProvider?.creationRules() ?? [], ruleProvider?.levelUpRules() ?? [])
    }

    /// A Character made from the Rules without the screen, for a person of a story: the same run as "New Character from
    /// Rule", fitted to the concept by `model`. Without a model, and when the model fails, the Rules' dice decide.
    /// - Returns: its id; `nil` when the Rule is gone, has no action lines or the Character could not be saved.
    /// - Parameter description: what the Character is described as when the model writes nothing.
    @MainActor
    public func generateCharacter(
        ruleId: UUID, levelUpRuleId: UUID?, level: Int, name: String, concept: String, description: String = "",
        model: AdventureWriterModel?
    ) async throws -> UUID? {
        guard let steps = generatorSteps else { return nil }
        return try await Self.generateCharacter(
            steps: steps, ruleId: ruleId, levelUpRuleId: levelUpRuleId, level: level, name: name, concept: concept,
            description: description, model: model
        )
    }

    @MainActor
    static func generateCharacter(
        steps: CharacterGeneratorSteps, ruleId: UUID, levelUpRuleId: UUID?, level: Int, name: String, concept: String,
        description: String = "", model: AdventureWriterModel?
    ) async throws -> UUID? {
        guard let rule = steps.rule(ruleId) else { return nil }
        let level = min(max(level, 1), CharacterRuleAction.largestLevel)
        let levelUp = level > 1 ? levelUpRuleId.flatMap(steps.rule) : nil
        let tables = steps.tables(rule) + (levelUp.map(steps.tables) ?? [])
        var composed = CharacterRuleComposer.compose(
            creation: rule, levelUp: levelUp, level: level, tables: tables, blueprint: steps.blueprint
        )
        let run = composed.run
        guard run.actions.contains(where: { if case .blueprint = $0.kind { false } else { true } }) else { return nil }
        var random = SystemRandomNumberGenerator()
        composed.run.rollAll(using: &random)

        var advice = CharacterAdvice()
        if let model {
            try Task.checkCancellation()
            do {
                advice = try await steps.advise(
                    CharacterAdvisor.request(for: composed.run, ruleName: rule.name, concept: concept), model
                )
                composed.run.apply(advice, using: &random)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                Logger(subsystem: "CharacterRPG", category: "RuleGenerator")
                    .notice("Character advice failed, the dice decide: \(error.localizedDescription, privacy: .private)")
            }
        }
        try Task.checkCancellation()

        let leveled = CharacterRuleComposer.leveled(composed.run.values, of: composed.sheet, level: level)
        return await steps.create(CharacterGeneratorResult(
            ruleId: rule.id,
            ruleName: rule.name,
            name: name.isEmpty ? advice.name : name,
            sheet: composed.sheet,
            values: composed.sheet.values(from: leveled.values),
            blueprintLink: composed.run.actions.compactMap { if case let .blueprint(link) = $0.kind { link } else { nil } }.first,
            level: leveled.level,
            description: advice.description.isEmpty ? description : advice.description,
            tags: advice.tags
        ))
    }

    /// The Tables the steps link to, each once, with their rows.
    @MainActor
    func ruleTables(of rule: CharacterCreationRule) -> [CharacterRuleTable] {
        var seen = Set<UUID>()
        return rule.steps.flatMap { LinkReplaceController.links(for: $0.text) }.compactMap { link in
            guard link.module == .table, seen.insert(link.itemId).inserted,
                  let table = tableRoot.itemControllable.itemSync(for: link.itemId) as? TableModel, !table.isHidden else { return nil }
            return CharacterRuleTable(
                link: link.originalMarkDown, name: table.name, rows: table.entries.map { ($0.name, $0.content) }
            )
        }
    }

    /// The blueprint Character `link` names, `nil` when it is gone.
    @MainActor
    private func blueprintModel(of link: String) -> ValueModel? {
        guard let id = LinkReplaceController.links(for: link).first(where: { $0.module == .value })?.itemId,
              let model = itemController.itemSync(for: id, noGame: true), !model.isHidden else { return nil }
        return model
    }

    /// The entries of the blueprint as the preview needs them: a formula is its links written as the names they stand for.
    @MainActor
    func blueprintSheet(of link: String) -> CharacterRuleSheet? {
        guard let model = blueprintModel(of: link) else { return nil }
        var sheet = CharacterRuleSheet(actions: [])
        sheet.fields = model.entries.filter { $0.valueId == nil }.map { entry in
            let links = LinkReplaceController.links(for: entry.value)
            var expression: String?
            if entry.type == .number, !links.isEmpty {
                var text = ValueEntryModel.baseText(of: entry.value)
                for link in links {
                    let target = model.entries.first { $0.id == link.entryId }
                    text = text.replacing(link.originalMarkDown, with: target?.name ?? "0")
                }
                expression = text
            }
            return CharacterRuleSheet.Field(name: entry.name, type: entry.type, expression: expression)
        }
        return sheet
    }

    /// The Character of a run: a copy of the Rule's blueprint with its values, so its formulas are its own. A Rule without a
    /// blueprint gets one first, and a line that names it. Saved in the library also during a game.
    @MainActor
    func createCharacter(from result: CharacterGeneratorResult) async -> UUID? {
        let blueprintId: UUID
        if let link = result.blueprintLink, let model = blueprintModel(of: link) {
            blueprintId = model.id
        } else {
            let name = String(localized: "\(result.ruleName) – Blueprint", bundle: .module)
            let model = result.sheet.blueprint(named: name)
            itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
            blueprintId = model.id
            saveBlueprintLink(to: model, ruleId: result.ruleId)
        }

        let copyId = await editController.duplicate(itemId: blueprintId, withCopy: true)
        guard copyId != blueprintId, let character = itemController.copy(of: copyId) else { return nil }
        character.name = result.name
        character.parentId = nil
        character.level = result.level
        if !result.description.isEmpty { character.description = result.description }
        if !result.tags.isEmpty { character.tags = result.tags }
        var missing = result.sheet.fields
        for index in character.entries.indices {
            let id = character.entries[index].name.lowercased()
            guard let place = missing.firstIndex(where: { $0.id == id }) else { continue }
            let field = missing.remove(at: place)
            // A formula calculates itself.
            if field.expression == nil, character.entries[index].valueId == nil, let value = result.values[field.id] {
                character.entries[index].value = value
            }
        }
        // A value the blueprint has no entry for (a line added later) is not lost. What a new formula names gets its entry
        // too, even when it is 0.
        let formulas = missing.filter { $0.expression != nil }
        let named = Set(formulas.flatMap { CharacterRuleSheet.names(in: $0.expression ?? "") }.map { $0.lowercased() })
        for field in missing where field.expression == nil {
            let value = result.values[field.id] ?? ""
            guard named.contains(field.id) || (!value.isEmpty && value != "0") else { continue }
            character.entries.append(ValueEntryModel(id: UUID(), name: field.name, type: field.type, value: value))
        }
        let firstFormula = character.entries.count
        character.entries += formulas.map { ValueEntryModel(id: UUID(), name: $0.name, type: $0.type, value: "0") }
        for (offset, field) in formulas.enumerated() {
            character.entries[firstFormula + offset].value = CharacterRuleSheet.linked(field.expression ?? "", in: character)
        }
        // A height the Rule rolled as a value of the sheet; the level is the one that was chosen.
        if let height = CharacterSheetTraits(of: character, group: { itemController.itemSync(for: $0) }).bodyHeight {
            character.bodyHeight = height
        }
        // The Rule it was made with, for a later level-up.
        character.entries.append(ValueEntryModel(
            id: UUID(), name: String(localized: "Rule", bundle: .module), type: .text,
            value: LinkBuilder.markdown(name: result.ruleName, module: .rule, itemId: result.ruleId)
        ))
        itemController.replaceImportedModel(model: character, isInsert: false, forceSave: true)
        return character.id
    }

    /// Adds the line that names the blueprint to the first step of the Rule. The other action lines stay as they are written,
    /// also one with a mistake in it, which the game master still wants to correct.
    @MainActor
    private func saveBlueprintLink(to model: ValueModel, ruleId: UUID) {
        guard let rule = ruleProvider?.creationRule(ruleId), let step = rule.steps.first else { return }
        let link = LinkBuilder.markdown(name: model.name, module: .value, itemId: model.id)
        let kept = step.text.split(separator: "\n").map(String.init).filter { line in
            guard CharacterRuleAction.isActionLine(line) else { return false }
            if case .blueprint = CharacterRuleAction(line: line)?.kind { return false }
            return true
        }
        ruleProvider?.saveActionLines([step.id: [CharacterRuleAction(.blueprint(link: link)).line] + kept], ruleId: ruleId)
    }
}

#endif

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
            write: { rule, tables, model, isLevelUp in
                try await CharacterRuleActionWriter.write(rule, tables: tables, model: model, isLevelUp: isLevelUp)
            },
            saveSteps: { [weak self] steps, ruleId in self?.ruleProvider?.saveSteps(steps, ruleId: ruleId) },
            blueprint: { [weak self] link in self?.blueprintSheet(of: link) },
            create: { [weak self] result in await self?.createCharacter(from: result) },
            levelUpRules: { [weak self] in self?.ruleProvider?.levelUpRules() ?? [] },
            allTables: { [weak self] in self?.tableChoices() ?? [] },
            template: { [weak self] id in self?.ruleTemplate(of: id) }
        )
    }

    /// The entries of the Character `id` as a template, those of its groups with them; `nil` for a folder, a collection and
    /// a Character that is gone.
    @MainActor
    func ruleTemplate(of id: UUID) -> CharacterRuleTemplate? {
        guard let model = itemController.itemSync(for: id, noGame: true), !model.isHidden,
              !model.isFolder, !model.category.isCollection else { return nil }
        let models = withGroups(model) { itemController.itemSync(for: $0, noGame: true) }
        var sheet = CharacterRuleSheet(actions: [])
        var known = Set<String>()
        sheet.fields = models.flatMap(\.entries).filter { $0.valueId == nil && !$0.name.isEmpty }.compactMap { entry in
            guard known.insert(entry.name.lowercased()).inserted else { return nil }
            return CharacterRuleSheet.Field(name: entry.name, type: entry.type, expression: Self.expression(of: entry, in: models))
        }
        return CharacterRuleTemplate(name: model.name, sheet: sheet)
    }

    /// `model` and the sub-Characters its group entries stand for, all the way down.
    @MainActor
    private func withGroups(_ model: ValueModel, item: (UUID) -> ValueModel?) -> [ValueModel] {
        var models = [model]
        var seen: Set<UUID> = [model.id]
        var index = 0
        while index < models.count, models.count <= RecursionLimits.maxValueLinkDepth {
            for id in models[index].entries.compactMap(\.valueId) where seen.insert(id).inserted {
                if let group = item(id) { models.append(group) }
            }
            index += 1
        }
        return models
    }

    /// What a calculated entry is made of, its links written as the names they stand for; `nil` for a plain entry.
    @MainActor
    private static func expression(of entry: ValueEntryModel, in models: [ValueModel]) -> String? {
        let links = LinkReplaceController.links(for: entry.value)
        guard entry.type == .number || entry.type == .decimal, !links.isEmpty else { return nil }
        var text = ValueEntryModel.baseText(of: entry.value)
        for link in links {
            let target = models.lazy.flatMap(\.entries).first { $0.id == link.entryId }
            text = text.replacing(link.originalMarkDown, with: target?.name ?? "0")
        }
        return text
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
    /// - Parameters:
    ///   - description: what the Character is described as when the model writes nothing.
    ///   - templateId: the Character whose entries the new one gets, as on the screen.
    ///   - language: the language of the story in English ("German"); `nil` writes in that of the Rule.
    @MainActor
    public func generateCharacter(
        ruleId: UUID, levelUpRuleId: UUID?, level: Int, name: String, concept: String, description: String = "",
        model: AdventureWriterModel?, templateId: UUID? = nil, language: String? = nil
    ) async throws -> UUID? {
        guard let steps = generatorSteps else { return nil }
        return try await Self.generateCharacter(
            steps: steps, ruleId: ruleId, levelUpRuleId: levelUpRuleId, level: level, name: name, concept: concept,
            description: description, model: model, templateId: templateId, language: language
        )
    }

    @MainActor
    static func generateCharacter(
        steps: CharacterGeneratorSteps, ruleId: UUID, levelUpRuleId: UUID?, level: Int, name: String, concept: String,
        description: String = "", model: AdventureWriterModel?, templateId: UUID? = nil, language: String? = nil
    ) async throws -> UUID? {
        guard let rule = steps.rule(ruleId) else { return nil }
        let level = min(max(level, 1), CharacterRuleAction.largestLevel)
        let levelUp = level > 1 ? levelUpRuleId.flatMap(steps.rule) : nil
        let tables = steps.tables(rule) + (levelUp.map(steps.tables) ?? [])
        var composed = CharacterRuleComposer.compose(
            creation: rule, levelUp: levelUp, level: level, tables: tables, blueprint: steps.blueprint
        )
        guard composed.run.actions.contains(where: { $0.step.kind != .blueprint }) else { return nil }
        var random = SystemRandomNumberGenerator()
        composed.run.rollAll(using: &random)

        var advice = CharacterAdvice()
        let logger = Logger(subsystem: "CharacterRPG", category: "RuleGenerator")
        if let model {
            try Task.checkCancellation()
            do {
                advice = try await steps.advise(
                    CharacterAdvisor.request(for: composed.run, ruleName: rule.name, concept: concept), model
                )
                let formulas = composed.sheet
                composed.run.applyBalanced(advice, sheet: formulas, using: &random)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                logger.notice("Character advice failed, the dice decide: \(error.localizedDescription, privacy: .private)")
            }
        }
        try Task.checkCancellation()

        // A template that is gone leaves the Rule's own sheet.
        let template = templateId.flatMap(steps.template)
        let sheet = template.map { $0.sheet.taking(rulesOf: CharacterRuleSheet(items: composed.run.items, tables: composed.rows)) }
            ?? composed.sheet
        let leveled = CharacterRuleComposer.leveled(composed.run.values, of: sheet, level: level)
        let additions = composed.run.additions
        let values = sheet.values(from: leveled.values, additions: additions)

        // The caller's description of its person is part of the concept, so the story goes on from it.
        if let model {
            do {
                let story = try await steps.tell(
                    CharacterStoryWriter.request(
                        for: composed.run, values: values, concept: concept, name: name,
                        language: language ?? CharacterStoryWriter.language(of: rule), using: &random
                    ), model
                )
                if !story.name.isEmpty { advice.name = story.name }
                if !story.description.isEmpty { advice.description = story.description }
                if !story.tags.isEmpty { advice.tags = story.tags }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                logger.notice("Character story failed: \(error.localizedDescription, privacy: .private)")
            }
            try Task.checkCancellation()
        }

        var named = name.isEmpty ? advice.name : name
        if named.isEmpty {
            named = CharacterFantasyNames.random(.init(values: composed.run.values), using: &random)
        }
        return await steps.create(CharacterGeneratorResult(
            ruleId: rule.id,
            ruleName: rule.name,
            name: named,
            sheet: sheet,
            values: values,
            additions: additions,
            blueprintLink: rule.blueprintLink,
            level: leveled.level,
            description: advice.description.isEmpty ? description : advice.description,
            tags: advice.tags,
            templateId: template == nil ? nil : templateId
        ))
    }

    /// The Tables the steps link to, in their words or their values, each once, with their rows.
    @MainActor
    func ruleTables(of rule: CharacterCreationRule) -> [CharacterRuleTable] {
        var seen = Set<UUID>()
        let texts = rule.steps.flatMap { [$0.text] + ($0.step?.links ?? []) }
        return texts.flatMap { LinkReplaceController.links(for: $0) }.compactMap { link in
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
    /// blueprint gets one first, and a line that names it. With a template it is a copy of that Character instead, which
    /// keeps its entries, groups, formulas and dice, and none of its values, story or photos. Saved in the library also
    /// during a game.
    @MainActor
    func createCharacter(from result: CharacterGeneratorResult) async -> UUID? {
        let isTemplate = result.templateId != nil
        let character: ValueModel
        let models: [ValueModel]
        if let templateId = result.templateId {
            // A template may keep its values in groups.
            guard let copy = await emptyCopy(of: templateId) else { return nil }
            (character, models) = copy
        } else {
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
            guard copyId != blueprintId, let copy = itemController.copy(of: copyId) else { return nil }
            // A blueprint is the sheet itself.
            (character, models) = (copy, [copy])
            character.parentId = nil
        }
        character.name = result.name
        character.level = result.level
        if !result.description.isEmpty { character.description = result.description }
        if !result.tags.isEmpty { character.tags = result.tags }
        var missing = result.sheet.fields
        for model in models {
            for index in model.entries.indices {
                let entry = model.entries[index]
                let id = entry.name.lowercased()
                let place = missing.firstIndex { $0.id == id }
                let field = place.map { missing.remove(at: $0) } ?? (isTemplate ? result.sheet.fields.first { $0.id == id } : nil)
                guard entry.valueId == nil else { continue }
                if isTemplate {
                    // The template's own formulas stay.
                    if Self.expression(of: entry, in: models) != nil { continue }
                    if let expression = field?.expression {
                        model.entries[index].value = CharacterRuleSheet.linked(expression, in: models)
                    } else {
                        model.entries[index].value = Self.templateValue(result.values[id], type: entry.type)
                    }
                } else if let field, field.expression == nil, let value = result.values[field.id] {
                    // A formula calculates itself.
                    model.entries[index].value = value
                }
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
            character.entries[firstFormula + offset].value = CharacterRuleSheet.linked(field.expression ?? "", in: models)
        }
        // Bought points and bonuses on a calculated value come on top of its calculation.
        for (id, amount) in result.additions where amount != 0 {
            guard result.sheet.fields.contains(where: { $0.id == id && $0.expression != nil }),
                  let model = models.first(where: { $0.entries.contains { $0.name.lowercased() == id && $0.valueId == nil } }),
                  let index = model.entries.firstIndex(where: { $0.name.lowercased() == id && $0.valueId == nil }) else { continue }
            var parts = ValueEntryModel.topLevelComponents(of: model.entries[index].value)
            parts[0] = Self.adding(amount, to: parts[0])
            model.entries[index].value = parts.joined(separator: "|")
        }
        // A height the Rule rolled as a value of the sheet; the level is the one that was chosen.
        if let height = CharacterSheetTraits(of: character, group: { itemController.itemSync(for: $0) }).bodyHeight {
            character.bodyHeight = height
        }
        // The Rule it was made with, for a later level-up. A template that was generated before has the entry already.
        let ruleEntry = String(localized: "Rule", bundle: .module)
        let ruleLink = LinkBuilder.markdown(name: result.ruleName, module: .rule, itemId: result.ruleId)
        if let index = character.entries.firstIndex(where: { $0.name == ruleEntry && $0.valueId == nil }) {
            character.entries[index].value = ruleLink
        } else {
            character.entries.append(ValueEntryModel(id: UUID(), name: ruleEntry, type: .text, value: ruleLink))
        }
        for model in models.reversed() {
            itemController.replaceImportedModel(model: model, isInsert: false, forceSave: true)
        }
        return character.id
    }

    /// A saved copy of the Character `templateId`, emptied: it keeps its entries, groups, formulas and dice, and has none of
    /// its values, story, tags or photos. `models` are the copy and its groups, to be saved again once they are filled.
    @MainActor
    private func emptyCopy(of templateId: UUID) async -> (character: ValueModel, models: [ValueModel])? {
        guard ruleTemplate(of: templateId) != nil else { return nil }
        let copyId = await editController.duplicate(itemId: templateId, withCopy: true)
        guard copyId != templateId, let character = itemController.copy(of: copyId) else { return nil }
        character.parentId = nil
        character.description = ""
        character.tags = []
        character.photoId = nil
        character.photos = []
        character.bodyHeight = ValueModel.defaultBodyHeight
        let models = withGroups(character) { itemController.copy(of: $0) }
        for model in models {
            for index in model.entries.indices where model.entries[index].valueId == nil {
                let entry = model.entries[index]
                // A formula stays, without what was added to its result.
                model.entries[index].value = Self.expression(of: entry, in: models) != nil
                    ? ValueEntryModel.baseText(of: entry.value) : Self.templateValue(nil, type: entry.type)
            }
        }
        return (character, models)
    }

    /// The ids of the groups of the Character `id`, all the way down. Deleting a Character keeps them, so who takes a
    /// Character back deletes these too.
    @MainActor
    public func groupIds(of id: UUID) -> [UUID] {
        guard let model = itemController.itemSync(for: id, noGame: true) else { return [] }
        return withGroups(model) { itemController.itemSync(for: $0, noGame: true) }.dropFirst().map(\.id)
    }

    /// The name of the Character `id` when it can be a template.
    @MainActor
    public func templateName(of id: UUID) -> String? {
        ruleTemplate(of: id)?.name
    }

    /// A monster or animal on the sheet of a template: no Rule fills it, so its values are empty.
    /// - Returns: its id; `nil` when the template is gone.
    @MainActor
    public func addCreature(fromTemplate templateId: UUID, name: String, description: String, level: Int) async -> UUID? {
        guard let (character, models) = await emptyCopy(of: templateId) else { return nil }
        character.name = name
        character.description = description
        character.category = .monster
        character.level = level
        for model in models.reversed() {
            itemController.replaceImportedModel(model: model, isInsert: false, forceSave: true)
        }
        return character.id
    }

    /// The value of an entry of a template: what the Rule gave, else empty.
    private static func templateValue(_ value: String?, type: ValueEntryModel.ValueType) -> String {
        switch type {
        case .text: value ?? ""
        case .number, .decimal: value.flatMap { $0.isEmpty ? nil : $0 } ?? "0"
        case .selection: value.map { $0.isEmpty || $0 == "0" } ?? true ? "" : "I"
        }
    }

    /// Writes the step that names the blueprint into the Rule: into the blueprint step it has, else as a new one.
    @MainActor
    private func saveBlueprintLink(to model: ValueModel, ruleId: UUID) {
        guard var steps = ruleProvider?.creationRule(ruleId)?.steps else { return }
        let link = LinkBuilder.markdown(name: model.name, module: .value, itemId: model.id)
        let step = RuleStep(kind: .blueprint, expression: link)
        if let index = steps.firstIndex(where: { $0.step?.kind == .blueprint }) {
            steps[index].step = step
        } else {
            steps.append(CharacterCreationRule.Step(
                id: UUID(), title: String(localized: "Blueprint Character", bundle: .module), text: "", step: step
            ))
        }
        ruleProvider?.saveSteps(steps, ruleId: ruleId)
    }
}

#endif

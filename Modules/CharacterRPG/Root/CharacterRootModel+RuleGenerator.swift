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
            allLists: { [weak self] in self?.listChoices() ?? [] }
        )
    }

    /// The blueprint Character `link` names; `nil` when it is gone or is no single Character.
    @MainActor
    private func blueprintModel(of link: String) -> ValueModel? {
        guard let id = LinkReplaceController.links(for: link).first(where: { $0.module == .value })?.itemId,
              let model = itemController.itemSync(for: id, noGame: true), !model.isHidden,
              !model.isFolder, !model.category.isCollection else { return nil }
        return model
    }

    /// The entries of the blueprint `link` names, those of its groups with them, with the values it holds.
    @MainActor
    func blueprintSheet(of link: String) -> CharacterRuleSheet? {
        guard let model = blueprintModel(of: link) else { return nil }
        let models = withGroups(model) { itemController.itemSync(for: $0, noGame: true) }
        var sheet = CharacterRuleSheet(actions: [])
        var known = Set<String>()
        sheet.fields = models.flatMap(\.entries).filter { $0.valueId == nil && !$0.name.isEmpty }.compactMap { entry in
            // A linked name ("[Abklingen](…)") is the value the Rules call by its words.
            let name = Self.ruleName(of: entry)
            guard known.insert(name.lowercased()).inserted else { return nil }
            let expression = Self.expression(of: entry, in: models)
            return CharacterRuleSheet.Field(
                name: name, type: entry.type, expression: expression,
                start: expression == nil ? Self.startValue(of: entry) : nil
            )
        }
        return sheet
    }

    /// What a blueprint's entry gives a new Character before its Rule runs: nothing for an empty one, a 0 or a mark.
    private static func startValue(of entry: ValueEntryModel) -> String? {
        switch entry.type {
        case .text: return entry.value.isEmpty ? nil : entry.value
        case .number, .decimal:
            let base = ValueEntryModel.baseText(of: entry.value)
            return base.isEmpty || base == "0" ? nil : base
        case .selection: return nil
        }
    }

    /// `model` and the sub-Characters its group entries stand for, all the way down.
    @MainActor
    private func withGroups(_ model: ValueModel, item: (UUID) -> ValueModel?) -> [ValueModel] {
        var models = [model]
        var seen: Set<UUID> = [model.id]
        // Level by level: the limit is on how deep the groups go, not on how many there are.
        var owners = [model]
        for _ in 0..<RecursionLimits.maxValueLinkDepth where !owners.isEmpty {
            var found: [ValueModel] = []
            for id in owners.flatMap(\.entries).compactMap(\.valueId) where seen.insert(id).inserted {
                if let group = item(id) { found.append(group) }
            }
            models += found
            owners = found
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
            text = text.replacing(link.originalMarkDown, with: target.map(Self.ruleName) ?? "0")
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
    ///   - language: the language of the story in English ("German"); `nil` writes in that of the Rule.
    @MainActor
    public func generateCharacter(
        ruleId: UUID, levelUpRuleId: UUID?, level: Int, name: String, concept: String, description: String = "",
        model: AdventureWriterModel?, language: String? = nil
    ) async throws -> UUID? {
        guard let steps = generatorSteps else { return nil }
        return try await Self.generateCharacter(
            steps: steps, ruleId: ruleId, levelUpRuleId: levelUpRuleId, level: level, name: name, concept: concept,
            description: description, model: model, language: language
        )
    }

    @MainActor
    static func generateCharacter(
        steps: CharacterGeneratorSteps, ruleId: UUID, levelUpRuleId: UUID?, level: Int, name: String, concept: String,
        description: String = "", model: AdventureWriterModel?, language: String? = nil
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

        let sheet = composed.sheet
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
            tags: advice.tags
        ))
    }

    /// The Tables the steps link to, in their words or their values, each once, with their rows; and the list Rules their
    /// values link to, with their entries.
    @MainActor
    func ruleTables(of rule: CharacterCreationRule) -> [CharacterRuleTable] {
        var seen = Set<UUID>()
        let texts = rule.steps.flatMap { [$0.text] + ($0.step?.links ?? []) }
        // Only a step's own list is taken from: a Rule its words link to is no list of it.
        let lists = rule.steps.flatMap { $0.step?.tables.map(\.link) ?? [] }
            .flatMap { LinkReplaceController.links(for: $0) }
            .compactMap { link -> CharacterRuleTable? in
                guard link.module == .rule, seen.insert(link.itemId).inserted,
                      let list = ruleProvider?.list(link.itemId) else { return nil }
                return CharacterRuleTable(link: link.originalMarkDown, name: list.name, rows: [], list: list.entries)
            }
        return lists + texts.flatMap { LinkReplaceController.links(for: $0) }.compactMap { link in
            guard link.module == .table, seen.insert(link.itemId).inserted else { return nil }
            return ruleTable(link.itemId, link: link.originalMarkDown)
        }
    }

    /// The Table `id` with its rows, under the link that names it; `nil` when it is gone.
    @MainActor
    func ruleTable(_ id: UUID, link: String) -> CharacterRuleTable? {
        guard let table = tableRoot.itemControllable.itemSync(for: id) as? TableModel, !table.isHidden else { return nil }
        return CharacterRuleTable(
            link: link, name: table.name, rows: table.entries.map { ($0.name, $0.content) },
            entryIds: Dictionary(table.entries.map { ($0.name.lowercased(), $0.id) }, uniquingKeysWith: { first, _ in first })
        )
    }

    /// The blueprint Character of a creation Rule: the one the Rule names, else a new one made from its steps, which the
    /// Rule names from then on. Its entries, groups, formulas, dice and values are the user's to change: every Character
    /// made with the Rule is a copy of it.
    /// - Returns: its id; `nil` when the Rule is gone or has no steps to make one from.
    @MainActor
    public func blueprintCharacter(ofRule ruleId: UUID) -> UUID? {
        guard let steps = generatorSteps, let rule = steps.rule(ruleId) else { return nil }
        if let link = rule.blueprintLink, let model = blueprintModel(of: link) { return model.id }
        guard rule.hasRunnableSteps else { return nil }
        let composed = CharacterRuleComposer.compose(
            creation: rule, levelUp: nil, level: 1, tables: steps.tables(rule), blueprint: { _ in nil }
        )
        return makeBlueprint(from: composed.sheet, ruleName: rule.name, ruleId: rule.id)
    }

    /// The blueprint the creation Rule names; `nil` while it names none that is there.
    @MainActor
    public func namedBlueprint(ofRule ruleId: UUID) -> UUID? {
        generatorSteps?.rule(ruleId)?.blueprintLink.flatMap { blueprintModel(of: $0)?.id }
    }

    /// The entries of the blueprint `id` and of its groups a stat block value can stand in.
    @MainActor
    func blueprintSlots(of id: UUID) -> [CharacterBlueprintMonster.Slot] {
        guard let model = itemController.itemSync(for: id, noGame: true) else { return [] }
        return withGroups(model) { itemController.itemSync(for: $0, noGame: true) }
            .flatMap(\.entries)
            .filter { $0.valueId == nil && !$0.name.isEmpty }
            .map { CharacterBlueprintMonster.Slot(name: Self.ruleName(of: $0), isNumber: $0.type == .number || $0.type == .decimal) }
    }

    /// Saves a new blueprint with the entries of `sheet` and names it in the Rule.
    @MainActor
    private func makeBlueprint(from sheet: CharacterRuleSheet, ruleName: String, ruleId: UUID) -> UUID {
        let model = sheet.blueprint(named: String(localized: "\(ruleName) – Blueprint", bundle: .module))
        var models = [model]
        for group in sheet.groups {
            Self.addGroup(named: group, id: UUID(), entryId: UUID(), to: &models)
        }
        for group in models.dropFirst() {
            itemController.replaceImportedModel(model: group, isInsert: true, forceSave: true)
        }
        itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
        fileBlueprint(model.id, ofRule: ruleId, ruleName: ruleName)
        saveBlueprintLink(to: model, ruleId: ruleId)
        return model.id
    }

    /// Puts the blueprint into the folder of its system, named like the folder of the Rule, or like the Rule when it is in
    /// none. A blueprint that is in a folder stays where it is.
    @MainActor
    public func fileBlueprint(_ blueprintId: UUID, ofRule ruleId: UUID, ruleName: String? = nil) {
        let rule = ruleProvider?.creationRule(ruleId)
        guard let blueprint = itemController.itemSync(for: blueprintId, noGame: true), blueprint.parentId == nil,
              let name = rule?.folderName ?? rule?.name ?? ruleName, !name.isEmpty else { return }
        let found = itemController.itemDataModel.items.lazy
            .compactMap { self.itemController.itemSync(for: $0, noGame: true) }
            .first { $0.isFolder && !$0.isHidden && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
        let folderId: UUID
        if let found {
            folderId = found.id
        } else {
            let folder = ValueModel(id: UUID(), name: name, category: .folder)
            itemController.replaceImportedModel(model: folder, isInsert: true, forceSave: true)
            folderId = folder.id
        }
        editController.addItem(itemId: blueprintId, parentId: folderId)
    }

    /// A saved copy of a blueprint, its formulas linking its own entries. `models` are the copy and its groups, to be saved
    /// again once they are changed.
    @MainActor
    private func copy(ofBlueprint id: UUID) async -> (character: ValueModel, models: [ValueModel])? {
        let copyId = await editController.duplicate(itemId: id, withCopy: true)
        guard copyId != id, let character = itemController.copy(of: copyId) else { return nil }
        character.parentId = nil
        return (character, withGroups(character) { itemController.copy(of: $0) })
    }

    /// The Character of a run: a copy of the Rule's blueprint, with the values of the run where they differ from the
    /// blueprint's. A Rule without a blueprint gets one first. Saved in the library also during a game.
    @MainActor
    func createCharacter(from result: CharacterGeneratorResult) async -> UUID? {
        let blueprintId: UUID
        if let link = result.blueprintLink, let model = blueprintModel(of: link) {
            blueprintId = model.id
        } else {
            blueprintId = makeBlueprint(from: result.sheet, ruleName: result.ruleName, ruleId: result.ruleId)
        }
        guard let (character, copies) = await copy(ofBlueprint: blueprintId) else { return nil }
        var models = copies
        // A blueprint of before lists were written into groups has none of them yet.
        var newGroups: Set<UUID> = []
        for group in result.sheet.groups where !Self.hasGroup(group, in: models) {
            let id = UUID()
            Self.addGroup(named: group, id: id, entryId: UUID(), to: &models)
            newGroups.insert(id)
        }
        var dice: [String: UUID] = [:]
        character.name = result.name
        character.level = result.level
        if !result.description.isEmpty { character.description = result.description }
        if !result.tags.isEmpty { character.tags = result.tags }
        var missing = result.sheet.fields
        for model in models {
            for index in model.entries.indices {
                let entry = model.entries[index]
                guard let place = missing.firstIndex(where: { $0.id == Self.ruleName(of: entry).lowercased() }) else { continue }
                let field = missing.remove(at: place)
                // A formula calculates itself, and a value that is the blueprint's stays as it is written there.
                guard entry.valueId == nil, field.expression == nil,
                      let value = result.values[field.id], !value.isEmpty, value != field.start else { continue }
                model.entries[index].value = Self.filled(entry, with: value)
            }
        }
        // A value the blueprint has no entry for (a line added later) is not lost. What a new formula names gets its entry
        // too, even when it is 0.
        let formulas = missing.filter { $0.expression != nil }
        let named = Set(formulas.flatMap { CharacterRuleSheet.names(in: $0.expression ?? "") }.map { $0.lowercased() })
        for field in missing where field.expression == nil {
            let value = result.values[field.id] ?? ""
            guard field.isWritten || named.contains(field.id) || (!value.isEmpty && value != "0") else { continue }
            Self.holder(ofGroup: field.group, in: models).entries.append(ValueEntryModel(
                id: UUID(), name: field.link ?? field.name, type: field.type, value: value,
                diceId: diceId(for: field.dice, cache: &dice)
            ))
        }
        // All of them first, so one calculation can name another; the links are written after.
        let added = formulas.map { field in
            let holder = Self.holder(ofGroup: field.group, in: models)
            holder.entries.append(ValueEntryModel(
                id: UUID(), name: field.link ?? field.name, type: field.type, value: "0",
                diceId: diceId(for: field.dice, cache: &dice)
            ))
            return (holder: holder, index: holder.entries.count - 1, expression: field.expression ?? "")
        }
        for item in added {
            item.holder.entries[item.index].value = CharacterRuleSheet.linked(item.expression, in: models)
        }
        // Bought points and bonuses on a calculated value come on top of its calculation.
        for (id, amount) in result.additions where amount != 0 {
            guard result.sheet.fields.contains(where: { $0.id == id && $0.expression != nil }),
                  let model = models.first(where: { $0.entries.contains { Self.ruleName(of: $0).lowercased() == id && $0.valueId == nil } }),
                  let index = model.entries.firstIndex(where: { Self.ruleName(of: $0).lowercased() == id && $0.valueId == nil })
            else { continue }
            var parts = ValueEntryModel.topLevelComponents(of: model.entries[index].value)
            parts[0] = Self.adding(amount, to: parts[0])
            model.entries[index].value = parts.joined(separator: "|")
        }
        // A height the Rule rolled as a value of the sheet; the level is the one that was chosen.
        if let height = CharacterSheetTraits(of: character, group: { itemController.itemSync(for: $0) }).bodyHeight {
            character.bodyHeight = height
        }
        // The Rule it was made with, for a later level-up. A blueprint may have the entry already.
        let ruleEntry = String(localized: "Rule", bundle: .module)
        let ruleLink = LinkBuilder.markdown(name: result.ruleName, module: .rule, itemId: result.ruleId)
        if let index = character.entries.firstIndex(where: { $0.name == ruleEntry && $0.valueId == nil }) {
            character.entries[index].value = ruleLink
        } else {
            character.entries.append(ValueEntryModel(id: UUID(), name: ruleEntry, type: .text, value: ruleLink))
        }
        for model in models.reversed() {
            itemController.replaceImportedModel(model: model, isInsert: newGroups.contains(model.id), forceSave: true)
        }
        return character.id
    }

    /// `entry`'s value with `value` in it: a number keeps its dice and modifiers, a selection is marked.
    private static func filled(_ entry: ValueEntryModel, with value: String) -> String {
        switch entry.type {
        case .text: return value
        case .number, .decimal:
            var parts = ValueEntryModel.topLevelComponents(of: entry.value)
            parts[0] = value
            return parts.joined(separator: "|")
        case .selection: return value == "0" ? entry.value : "I"
        }
    }

    /// The ids of the groups of the Character `id`, all the way down. Deleting a Character keeps them, so who takes a
    /// Character back deletes these too.
    @MainActor
    public func groupIds(of id: UUID) -> [UUID] {
        guard let model = itemController.itemSync(for: id, noGame: true) else { return [] }
        return withGroups(model) { itemController.itemSync(for: $0, noGame: true) }.dropFirst().map(\.id)
    }

    /// A monster or animal on the blueprint of a creation Rule: its entries with the values the blueprint holds; no step of
    /// the Rule runs for it.
    /// - Returns: its id; `nil` when the Rule has no blueprint and no steps to make one from.
    @MainActor
    public func addCreature(ofRule ruleId: UUID, name: String, description: String, level: Int) async -> UUID? {
        guard let blueprintId = blueprintCharacter(ofRule: ruleId),
              let (character, models) = await copy(ofBlueprint: blueprintId) else { return nil }
        character.name = name
        character.description = description
        character.category = .monster
        character.level = level
        character.tags = []
        character.photoId = nil
        character.photos = []
        for model in models {
            for index in model.entries.indices {
                let entry = model.entries[index]
                guard entry.valueId == nil, entry.type == .number, Self.expression(of: entry, in: models) == nil,
                      CharacterRuleComposer.levelNames.contains(Self.ruleName(of: entry).lowercased()) else { continue }
                model.entries[index].value = Self.filled(entry, with: String(level))
            }
        }
        for model in models.reversed() {
            itemController.replaceImportedModel(model: model, isInsert: false, forceSave: true)
        }
        return character.id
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

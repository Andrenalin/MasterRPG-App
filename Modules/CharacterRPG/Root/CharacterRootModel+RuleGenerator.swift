// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import GeneratorRPG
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
            create: { [weak self] result in await self?.createCharacter(from: result) }
        )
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

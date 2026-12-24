// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation

extension CharacterRootModel {
    /// The real modules behind "Level Up"; `nil` while no module hands in the Rules.
    @MainActor
    var levelUpSteps: CharacterLevelUpSteps? {
        guard ruleProvider != nil else { return nil }
        return CharacterLevelUpSteps(
            rules: { [weak self] in self?.ruleProvider?.levelUpRules() ?? [] },
            rule: { [weak self] id in self?.ruleProvider?.creationRule(id) },
            tables: { [weak self] rule in self?.ruleTables(of: rule) ?? [] },
            allTables: { [weak self] in self?.tableChoices() ?? [] },
            saveActions: { [weak self] lines, ruleId in self?.ruleProvider?.saveActionLines(lines, ruleId: ruleId) },
            character: { [weak self] id in self?.levelUpCharacter(id) },
            apply: { [weak self] result in self?.applyLevelUp(result) ?? false }
        )
    }

    /// The Character and the groups that are its own (not the Characters it links to), as an editor would change them.
    @MainActor
    private func ownModels(of characterId: UUID) -> [ValueModel] {
        guard let character = editController.editModel(for: characterId) else { return [] }
        var models = [character]
        var seen: Set<UUID> = [characterId]
        var index = 0
        while index < models.count {
            for groupId in models[index].entries.compactMap(\.valueId) where seen.insert(groupId).inserted {
                guard let group = editController.editModel(for: groupId), group.groupId != nil else { continue }
                models.append(group)
            }
            index += 1
        }
        return models
    }

    /// The name an entry's value goes by in the Rules.
    private static func ruleName(of entry: ValueEntryModel) -> String {
        entry.name.withoutLink().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether the value is calculated from others: a number made of links.
    private static func isFormula(_ entry: ValueEntryModel) -> Bool {
        entry.supportsDice && !LinkReplaceController.links(for: ValueEntryModel.baseText(of: entry.value)).isEmpty
    }

    @MainActor
    func levelUpCharacter(_ characterId: UUID) -> CharacterLevelUpCharacter? {
        let models = ownModels(of: characterId)
        guard let character = models.first, !character.specialCategory else { return nil }
        var result = CharacterLevelUpCharacter(id: characterId, name: character.name, level: character.level)
        var seen: Set<String> = []
        for entry in models.flatMap(\.entries) where entry.valueId == nil {
            let name = Self.ruleName(of: entry)
            let key = name.lowercased()
            // The first entry of a name is the one.
            guard !name.isEmpty, seen.insert(key).inserted else { continue }
            result.names[key] = name
            if Self.isFormula(entry) {
                result.formulas.insert(key)
            } else {
                result.values[key] = entry.supportsDice ? ValueEntryModel.baseText(of: entry.value) : entry.value
            }
        }
        return result
    }

    /// `formula` with `amount` on top, taken into a number it ends with ("…*2+10" and 2 give "…*2+12").
    static func adding(_ amount: Int, to formula: String) -> String {
        func signed(_ number: Int) -> String {
            number > 0 ? "+\(number)" : "\(number)"
        }
        guard let match = formula.firstMatch(of: #/([+-])\s*(\d{1,9})\s*$/#), let number = Int(match.2),
              // Not the sign of a factor ("x*-2").
              let before = formula[..<match.range.lowerBound].last(where: { !$0.isWhitespace }), !"+-*/(".contains(before)
        else {
            return formula + signed(amount)
        }
        let total = (match.1 == "-" ? -number : number) + amount
        let rest = String(formula[..<match.range.lowerBound])
        return total == 0 ? rest : rest + signed(total)
    }

    /// Writes the new values and the level. Only the base of a number changes: damage and modifiers stay. Saved in the
    /// library also during a game.
    @MainActor
    func applyLevelUp(_ result: CharacterLevelUpResult) -> Bool {
        let models = ownModels(of: result.characterId)
        guard let character = models.first else { return false }
        var changedIds: Set<UUID> = [character.id]
        for change in result.changes {
            var place: (model: ValueModel, index: Int)?
            for model in models {
                if let index = model.entries.firstIndex(where: {
                    $0.valueId == nil && Self.ruleName(of: $0).lowercased() == change.id
                }) {
                    place = (model, index)
                    break
                }
            }
            guard let place else {
                // An amount without its formula is no value.
                guard !change.isAddition else { continue }
                let type: ValueEntryModel.ValueType = Int(change.new) == nil ? .text : .number
                character.entries.append(ValueEntryModel(id: UUID(), name: change.name, type: type, value: change.new))
                continue
            }
            var entry = place.model.entries[place.index]
            if entry.supportsDice {
                var parts = ValueEntryModel.topLevelComponents(of: entry.value)
                if change.isAddition {
                    guard let amount = Int(change.new) else { continue }
                    parts[0] = Self.adding(amount, to: parts[0])
                } else {
                    parts[0] = change.new
                }
                entry.value = parts.joined(separator: "|")
            } else {
                entry.value = change.new
            }
            place.model.entries[place.index] = entry
            changedIds.insert(place.model.id)
        }
        character.level = result.level
        let message = String(localized: "Level Up", bundle: .module)
        // The groups first: the Character's save shows the whole new state.
        for model in models.reversed() where changedIds.contains(model.id) {
            editController.save(updated: model, message: message, forceSave: true)
        }
        editController.editorModel.sheetRootModel?.updateFromRoot()
        return true
    }
}

#endif

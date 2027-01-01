// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import DiceRPG
import Foundation
import GeneratorRPG
import PhotoRPG

// MARK: - Generated from a PDF

extension EditController {
    /// Saves the Character a character sheet PDF was read into, in the library also during a game
    /// (like `generateQuickCharacter`). Nothing is saved before this call: a cancelled import
    /// leaves no Character, no dice and no photo behind.
    ///
    /// In this order: the portrait photo, the groups (one per table of the sheet) as hidden
    /// sub-Characters, then the Character with the entries outside any table and a group entry
    /// for each group.
    /// - Parameters:
    ///   - name: the Character's name, the PDF's name.
    ///   - portraitData: the image the PDF module found; `nil` for none.
    ///   - description: the Character's description (the text of a stat block that no entry took).
    ///
    /// May use a Character of the library instead: an equal one is taken as it is, one of the same name gets the entries
    /// and groups it lacks (see `ImportMatcher`). Portraits are used the same way.
    /// - Parameters:
    ///   - category: a filled sheet is a Character, a stat block a monster, which is what a search for monsters finds.
    ///   - hasOwnName: `false` for a made-up name ("Creature on page 5"), which is never merged.
    ///   - requiresMatchingValues: for a filled sheet, whose name is the file's and whose entries are those of every sheet of
    ///     its system: a Character is only the same when most of the values both have are the same.
    ///   - excluding: the Characters and Photos this import made or uses already.
    ///   - blueprint: makes a monster, a copy of the blueprint Character with the values of `result` written over it.
    @MainActor
    func importCharacter(
        result: CharacterImportResult,
        name: String,
        hasOwnName: Bool = true,
        portraitData: Data?,
        description: String = "",
        category: ItemListCategory = .character,
        reuses: Bool = false,
        requiresMatchingValues: Bool = false,
        excluding: Set<UUID> = [],
        blueprint: CharacterBlueprintMonster.Blueprint? = nil
    ) async -> CharacterImportSaved {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let (character, groups) = blueprint.flatMap { makeMonster(on: $0, result: result, name: name, description: description) }
            ?? makeImportedCharacter(result: result, name: name, description: description, category: category)

        if reuses, let used = await useExisting(
            for: character, groups: groups, result: result, mayMerge: hasOwnName,
            minimumAgreement: requiresMatchingValues ? 0.75 : 0, excluding: excluding
        ) {
            return used
        }

        var photo: (id: UUID, isReused: Bool)?
        if let portraitData {
            photo = await root.photoRoot.importPhoto(data: portraitData, name: name, reuses: reuses, excluding: excluding)
        }
        character.photoId = photo?.id
        character.photos = photo.map { [$0.id] } ?? []
        await createDice(result.pendingDice, usedBy: result)

        for group in groups {
            itemController.replaceImportedModel(model: group, isInsert: true, forceSave: true)
        }
        itemController.replaceImportedModel(model: character, isInsert: true, forceSave: true)
        return CharacterImportSaved(
            id: character.id, name: name, origin: .made, photoId: photo?.id, isPhotoReused: photo?.isReused ?? false
        )
    }

    /// The monster and its groups as they would be saved, without a portrait; `nil` when the blueprint is gone.
    @MainActor
    private func makeMonster(
        on blueprint: CharacterBlueprintMonster.Blueprint, result: CharacterImportResult, name: String, description: String
    ) -> (character: ValueModel, groups: [ValueModel])? {
        guard let (character, groups) = unsavedCopy(of: blueprint.id) else { return nil }
        character.name = name
        character.description = description
        character.category = .monster
        character.tags = []
        character.photoId = nil
        character.photos = []
        CharacterBlueprintMonster.fill(
            [character] + groups, with: result.sections.flatMap(\.entries), matches: blueprint.matches
        )
        character.takeSheetTraits { id in groups.first { $0.id == id } }
        return (character, groups)
    }

    /// The Character and its groups as they would be saved, without a portrait.
    @MainActor
    private func makeImportedCharacter(
        result: CharacterImportResult, name: String, description: String, category: ItemListCategory
    ) -> (character: ValueModel, groups: [ValueModel]) {
        let character = ValueModel(
            id: UUID(),
            name: name,
            description: description,
            category: category
        )
        var groups: [ValueModel] = []
        // The model that holds each entry, to point a formula to it.
        var holder: [UUID: ValueModel] = [:]
        for section in result.sections {
            let entries = section.entries.map {
                ValueEntryModel(id: $0.id, name: $0.name, type: Self.valueType(of: $0.kind), value: $0.value, diceId: $0.diceId)
            }
            if section.title.isEmpty {
                character.entries.append(contentsOf: entries)
                entries.forEach { holder[$0.id] = character }
                continue
            }
            let group = ValueModel(
                id: UUID(),
                name: section.title,
                category: .item,
                displayState: DisplayStateMask.groupHidden.rawValue,
                groupId: character.id
            )
            group.entries = entries
            entries.forEach { holder[$0.id] = group }
            groups.append(group)
            character.entries.append(ValueEntryModel(id: UUID(), name: section.title, type: .text, value: "", valueId: group.id))
        }
        applyFormulas(of: result, holder: holder)
        character.takeSheetTraits { id in groups.first { $0.id == id } }
        return (character, groups)
    }

    // MARK: - A Character of the library

    /// An entry of a Character with the group entry it stands in, `nil` for one of the Character itself.
    private struct ImportRow {
        var groupEntry: ValueEntryModel?
        var entry: ValueEntryModel

        var name: String { groupEntry.map { "\($0.name)/\(entry.name)" } ?? entry.name }
    }

    @MainActor
    private func importRows(of model: ValueModel, group: (UUID) -> ValueModel?) -> [ImportRow] {
        model.entries.flatMap { entry -> [ImportRow] in
            guard let groupId = entry.valueId, let found = group(groupId) else { return [ImportRow(entry: entry)] }
            return found.entries.map { ImportRow(groupEntry: entry, entry: $0) }
        }
    }

    private func importContent(of rows: [ImportRow]) -> ImportContent {
        ImportContent(entries: rows.map {
            ImportContent.Entry(name: $0.name, text: ValueEntryModel.baseText(of: $0.entry.value))
        })
    }

    /// The Character of the library that stands for `new`, with what it lacked added to it; `nil` when `new` has to be saved.
    @MainActor
    private func useExisting(
        for new: ValueModel, groups: [ValueModel], result: CharacterImportResult, mayMerge: Bool, minimumAgreement: Double,
        excluding: Set<UUID>
    ) async -> CharacterImportSaved? {
        let candidates = itemController.importCandidates(named: new.name, excluding: excluding).filter { $0.groupId == nil }
        guard !candidates.isEmpty else { return nil }
        let library = { [itemController] (id: UUID) in itemController.itemSync(for: id, noGame: true) }
        let newRows = importRows(of: new) { id in groups.first { $0.id == id } }
        let match = ImportMatcher.match(
            importContent(of: newRows),
            among: candidates.map { ($0.id, importContent(of: importRows(of: $0, group: library))) },
            mayMerge: mayMerge, minimumAgreement: minimumAgreement
        )
        switch match {
        case .none:
            return nil
        case .equal(let id):
            guard let existing = candidates.first(where: { $0.id == id }) else { return nil }
            return CharacterImportSaved(
                id: id, name: existing.name, origin: .reused, photoId: existing.photoId, isPhotoReused: true
            )
        case .differs(let id, let missing):
            guard let existing = candidates.first(where: { $0.id == id }) else { return nil }
            if !missing.isEmpty { await createDice(result.pendingDice, usedBy: result) }
            let added = merge(
                new, groups: groups, rows: newRows, missing: Set(missing), into: existing.copy(),
                oldRows: importRows(of: existing, group: library)
            )
            return CharacterImportSaved(
                id: id, name: existing.name, origin: added.isEmpty ? .reused : .merged(added: added),
                photoId: existing.photoId, isPhotoReused: true
            )
        }
    }

    /// Adds the rows `missing` of the new Character to `target`: into its group of the same name, else with their group.
    /// Links between the added entries and the ones `target` has are pointed at those.
    @MainActor
    private func merge(
        _ new: ValueModel, groups: [ValueModel], rows: [ImportRow], missing: Set<Int>, into target: ValueModel, oldRows: [ImportRow]
    ) -> [ImportAddition] {
        guard !missing.isEmpty else { return [] }
        // The ids of the new Character that stand for ids of the library.
        var replacements = [new.id.uuidString: target.id.uuidString]
        var left = Dictionary(grouping: oldRows) { ImportMatcher.normalizedName($0.name) }
        for (index, row) in rows.enumerated() where !missing.contains(index) {
            let key = ImportMatcher.normalizedName(row.name)
            guard let old = left[key]?.first else { continue }
            left[key]?.removeFirst()
            replacements[row.entry.id.uuidString] = old.entry.id.uuidString
            if let newGroup = row.groupEntry?.valueId, let oldGroup = old.groupEntry?.valueId {
                replacements[newGroup.uuidString] = oldGroup.uuidString
            }
        }

        var added: [ImportAddition] = []
        var changedGroups: [UUID: ValueModel] = [:]
        var newGroups: [ValueModel] = []
        var appended = Set<UUID>()
        for (index, row) in rows.enumerated() where missing.contains(index) {
            guard let groupEntry = row.groupEntry else {
                target.entries.append(row.entry)
                appended.insert(row.entry.id)
                added.append(ImportAddition(itemId: target.id, entryId: row.entry.id))
                continue
            }
            let wanted = ImportMatcher.normalizedName(groupEntry.name)
            let oldGroupId = target.entries.first {
                $0.valueId != nil && $0.id != groupEntry.id && ImportMatcher.normalizedName($0.name) == wanted
            }?.valueId
            if let oldGroupId, let group = changedGroups[oldGroupId] ?? itemController.itemSync(for: oldGroupId, noGame: true)?.copy() {
                group.entries.append(row.entry)
                changedGroups[oldGroupId] = group
                appended.insert(row.entry.id)
                added.append(ImportAddition(itemId: oldGroupId, entryId: row.entry.id))
                if let newGroup = groupEntry.valueId { replacements[newGroup.uuidString] = oldGroupId.uuidString }
            } else if !appended.contains(groupEntry.id), let group = groups.first(where: { $0.id == groupEntry.valueId }) {
                // The whole group is new: it comes once, with all of its entries.
                group.groupId = target.id
                target.entries.append(groupEntry)
                newGroups.append(group)
                appended.insert(groupEntry.id)
                appended.formUnion(group.entries.map(\.id))
                added.append(ImportAddition(itemId: target.id, entryId: groupEntry.id))
                added.append(ImportAddition(itemId: group.id, entryId: nil))
            }
        }

        for model in [target] + Array(changedGroups.values) + newGroups {
            for index in model.entries.indices where appended.contains(model.entries[index].id) {
                let value = replacements.reduce(model.entries[index].value) { $0.replacingOccurrences(of: $1.key, with: $1.value) }
                if value != model.entries[index].value { model.entries[index].value = value }
            }
        }
        for group in newGroups {
            itemController.replaceImportedModel(model: group, isInsert: true, forceSave: true)
        }
        for group in changedGroups.values {
            itemController.replaceImportedModel(model: group, isInsert: false, forceSave: true)
        }
        itemController.replaceImportedModel(model: target, isInsert: false, forceSave: true)
        return added
    }

    // MARK: - Pieces

    /// The value of every entry with a validated formula: the formula with a link to each entry
    /// it is calculated from.
    @MainActor
    private func applyFormulas(of result: CharacterImportResult, holder: [UUID: ValueModel]) {
        for entry in result.sections.flatMap(\.entries) {
            guard let formula = entry.formula, let model = holder[entry.id],
                  let index = model.entries.firstIndex(where: { $0.id == entry.id }) else { continue }
            var text = formula.text
            var used: [String: Int] = [:]
            var isComplete = true
            for (number, referenceId) in formula.references.enumerated() {
                guard let target = holder[referenceId], target.entries.contains(where: { $0.id == referenceId }) else {
                    isComplete = false
                    break
                }
                // The n-th link to the same entry in one text is number n.
                let key = "\(target.id)/\(referenceId)"
                let linkNumber = used[key, default: 0]
                used[key] = linkNumber + 1
                text = text.replacingOccurrences(of: "{\(number)}", with: target.url(linkNumber: linkNumber, entryId: referenceId))
            }
            if isComplete { model.entries[index].value = text }
        }
    }

    /// The dice items the sheet needs and the library does not have, made when the result is
    /// saved (a cancelled import makes none). Only dice an entry uses.
    @MainActor
    private func createDice(_ pending: [CharacterImportResult.PendingDice], usedBy result: CharacterImportResult) async {
        let used = Set(result.sections.flatMap(\.entries).compactMap(\.diceId))
        for item in pending where used.contains(item.id) {
            guard let expression = DiceExpression(item.text) else { continue }
            let model = Self.diceModel(id: item.id, expression: expression)
            await root.diceRoot.itemControllable.insertNew(model: model, forceSave: true)
        }
    }

    /// The dice item of a formula, named by it.
    static func diceModel(id: UUID, expression: DiceExpression) -> DiceModel {
        var dice: [DieModel] = []
        for term in expression.terms {
            for _ in 0..<term.count { dice.append(DieModel(id: UUID(), die: RawDie(text: "d\(term.sides)"))) }
        }
        return DiceModel(id: id, name: expression.text, category: .rules, dice: dice, modifier: Double(expression.modifier))
    }

    static func valueType(of kind: CharacterTemplate.ValueKind) -> ValueEntryModel.ValueType {
        switch kind {
        case .text, .selection: .text
        case .number: .number
        case .decimal: .decimal
        }
    }

}

/// The Character an import saved, or the one of the library it uses.
struct CharacterImportSaved {
    var id: UUID
    var name: String
    var origin: ImportOrigin
    /// The portrait of the Character; `nil` without one.
    var photoId: UUID?
    /// The portrait was a Photo of the library already.
    var isPhotoReused = false
}

#endif

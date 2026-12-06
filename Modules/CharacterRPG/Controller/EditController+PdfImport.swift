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
    /// - Returns: the new Character's id.
    @MainActor
    func saveImportedCharacter(
        result: CharacterImportResult,
        name: String,
        portraitData: Data?
    ) async -> UUID {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let photoId = await portraitData.asyncFlatMap { await addPortraitPhoto(data: $0, name: name) }
        await createDice(result.pendingDice, usedBy: result)

        let character = ValueModel(
            id: UUID(),
            name: name,
            category: .item,
            photoId: photoId,
            photos: photoId.map { [$0] } ?? []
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

        for group in groups {
            itemController.replaceImportedModel(model: group, isInsert: true, forceSave: true)
        }
        itemController.replaceImportedModel(model: character, isInsert: true, forceSave: true)
        return character.id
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
            var dice: [DieModel] = []
            for term in expression.terms {
                for _ in 0..<term.count { dice.append(DieModel(id: UUID(), die: RawDie(text: "d\(term.sides)"))) }
            }
            let model = DiceModel(id: item.id, name: expression.text, category: .rules, dice: dice, modifier: Double(expression.modifier))
            await root.diceRoot.itemControllable.insertNew(model: model, forceSave: true)
        }
    }

    private static func valueType(of kind: CharacterTemplate.ValueKind) -> ValueEntryModel.ValueType {
        switch kind {
        case .text, .selection: .text
        case .number: .number
        case .decimal: .decimal
        }
    }

    /// A photo item with `data` as its file, named like the Character; `nil` when the file could
    /// not be written (the photo item is then removed again).
    @MainActor
    private func addPortraitPhoto(data: Data, name: String) async -> UUID? {
        let photoRoot = root.photoRoot
        let photoId = await photoRoot.itemControllable.addNew(type: .entry)
        photoRoot.editControllable.reset(name: name, description: nil, tags: nil, itemId: photoId, forceSave: true)
        do {
            try await photoRoot.editControllable.resetFile(data: data, itemId: photoId, path: "", forceSave: true)
            return photoId
        } catch {
            await photoRoot.itemControllable.delete(itemId: photoId)
            return nil
        }
    }
}

private extension Optional {
    func asyncFlatMap<Result>(_ transform: (Wrapped) async -> Result?) async -> Result? {
        guard let value = self else { return nil }
        return await transform(value)
    }
}

#endif

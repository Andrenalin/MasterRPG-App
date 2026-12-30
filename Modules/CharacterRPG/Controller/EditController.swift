// @copyright André Trettin

import CoreRPG
import Foundation
import Observation
import RegexBuilder
import SwiftUI
import DiceRPG
#if !os(tvOS)
import GeneratorRPG
#endif
import PdfRPG
import PhotoRPG
import TableRPG

@MainActor @Observable
final class ValueEditModel: Sendable {
    // The dice selection lives in `DiceDropSelectionEditor`. See CODE_AUDIT_31 §5.35.
    let selectionPdf: ItemSelectionModel = ItemSelectionModel()
    let selectionPhoto: ItemSelectionModel = ItemSelectionModel(selection: [], isSingleSelection: false, allowCollections: true, allowEntrySelection: false)
}

public struct LinkCharacterModuleTransferable: LinkDataTransferable {
    public var module: NetworkModules
    public let itemId: UUID
    public let entryId: UUID?
    public let name: String
    public let isMove: Bool

    public static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .characterLink)
        CodableRepresentation(contentType: .diceLink)
        CodableRepresentation(contentType: .pdfLink)
        CodableRepresentation(contentType: .tableLink)
    }
}

struct EditController: Sendable {
    @MainActor init(root: CharacterRootModel, itemController: ItemController, tagController: TagController) {
        self.root = root

        self.tagController = tagController
        self.itemController = itemController
        let sheetEditorModel = SheetEditorModel(module: itemController.config.module)
        let editorModel = ItemEditorModel(sheetEditorModel: sheetEditorModel)
        self.editorModel = editorModel
        self.valueEditModel = ValueEditModel()
    }

    let root: CharacterRootModel

    let itemController: ItemController
    let tagController: TagController

    let editorModel: ItemEditorModel
    let valueEditModel: ValueEditModel
}

extension EditController: EntryDataEditable {
    typealias Model = ValueModel

    var itemControllable: any ItemControllable { itemController }

    var canAddGroups: Bool { true }
}

extension EditController: CharacterTraitsEditable {
    @MainActor
    func updateTraits(_ traits: CharacterTraits, itemId: UUID, forceSave: Bool) {
        let level = min(max(traits.level, ValueModel.levelRange.lowerBound), ValueModel.levelRange.upperBound)
        let typed = traits.bodyHeight.trimmingCharacters(in: .whitespacesAndNewlines)
        saveField(
            itemId: itemId, \.level, to: level,
            message: String(localized: "Change Level", bundle: .module), forceSave: forceSave
        )
        saveField(
            itemId: itemId, \.bodyHeight, to: typed.isEmpty ? ValueModel.defaultBodyHeight : typed,
            message: String(localized: "Change Body Height", bundle: .module), forceSave: forceSave
        )
        saveField(
            itemId: itemId, \.vision, to: traits.vision,
            message: String(localized: "Change Sight", bundle: .module), forceSave: forceSave
        )
    }
}

extension EditController: SheetEditTypeControllable {
    var supportedSheetEditTypes: [SheetModelEditType] {
        [.text, .number, .decimal, .selection]
    }

    @MainActor
    func updateSheetEditType(itemId: UUID, entryId: UUID, editType: SheetModelEditType, forceSave: Bool) {
        guard let item = editModel(for: itemId), let valueType = ValueEntryModel.ValueType(editType: editType) else { return }
        guard item[entryId].type != valueType else { return }
        item[entryId].type = valueType
        save(updated: item, message: String(localized: "Change Value Type", bundle: .module), forceSave: forceSave)
    }
}

extension EditController {
    @MainActor
    public func gameValueEntryUpdate(
        itemId: UUID,
        entryId: UUID?
    ) -> NetworkCodableDataType? {
        guard let entryId,
              let character = itemController.itemSync(for: itemId),
              let entry = character.entries.first(where: { $0.id == entryId })
        else { return nil }

        // `itemId` is whichever item the row is currently displayed under —
        // for a nested value "group" table that's the group, not the root
        // Character. Walk up via groupId so the wire message always names
        // the root (what the receiver's sender guard checks against) plus a
        // path the receiver can replay to find the same nested entry.
        // See CODE_AUDIT_Game §5.3.
        guard let leafIndex = character.entries.firstIndex(where: { $0.id == entryId }) else {
            return nil
        }
        var indices = [leafIndex]
        var currentItem = character
        var currentItemId = itemId
        var depth = 0
        while let ownerId = currentItem.groupId {
            guard depth < RecursionLimits.maxValueLinkDepth,
                  let owner = itemController.itemSync(for: ownerId),
                  let linkIndex = owner.entries.firstIndex(where: { $0.valueId == currentItemId })
            else { return nil }
            indices.append(linkIndex)
            currentItem = owner
            currentItemId = ownerId
            depth += 1
        }
        let rootCharacterId = currentItemId
        let path = indices.count > 1 ? Array(indices.reversed()) : nil

        guard let data = GameValueEntryUpdate(
                  characterId: rootCharacterId,
                  entryId: entry.id,
                  name: entry.name,
                  typeRawValue: entry.type.rawValue,
                  isGenerator: entry.isGenerator,
                  value: entry.value,
                  displayState: entry.displayState,
                  path: path
              ).encodeData() else {
            return nil
        }
        return NetworkCodableDataType(
            id: rootCharacterId,
            type: .value,
            version: 1,
            data: data
        )
    }
}
 
// MARK: - EntryList editor

extension EditController {
    public var linkModules: [NetworkModules] { [.value, .dice, .pdf, .table] }
    
    public var additionalEntryViewType: AdditionalEntryViewType { .inline }
    
    @MainActor public func additionalRowView(for source: ItemRowModel, entry: any EntryDataAccessible, textModel: LinkHighlightTextModel?) -> AnyView {
        AnyView(AdditionalEntryRow(source: source, entry: entry, textModel: textModel).equatable())
    }
    
    @MainActor private func addLinkInName(link: String, module: NetworkModules, itemId: UUID, entryId: UUID, destinationItemId: UUID, destinationEntryId: UUID, forceSave: Bool) {
        guard let editModel = editModel(for: destinationItemId) else { return }
        var entry = editModel[destinationEntryId]
        
        let linkText = " " + LinkBuilder.markdown(name: link, module: module, itemId: itemId, entryId: entryId)
        entry.name = linkText
        editModel[destinationEntryId] = entry
        save(updated: editModel, message: String(localized: "Add Link", bundle: .module), forceSave: forceSave)
    }
    
    @MainActor public func add(link: String, module: NetworkModules, itemId: UUID, entryId: UUID?, destinationItemId: UUID, destinationEntryId: UUID, forceSave: Bool) {
        guard canAddLink(module: module, entryId: entryId), let item = editModel(for: destinationItemId) else { return }
        
        switch module {
        case .table:
            if let entryId {
                addLinkInName(link: link, module: module, itemId: itemId, entryId: entryId, destinationItemId: destinationItemId,  destinationEntryId: destinationEntryId, forceSave: forceSave)
            }
        case .dice:
            var entry = item[destinationEntryId]
            entry.diceId = itemId
            if entry.type != .number && entry.type != .decimal {
                entry.type = .number
            }
            item[destinationEntryId] = entry
            save(updated: item, message: String(localized: "Add Dice", bundle: .module), forceSave: forceSave)
        case .pdf:
            var entry = item[destinationEntryId]
            if entry.type != .text {
                entry.type = .text
                item[destinationEntryId] = entry
                save(updated: item, message: String(localized: "Change Value Type", bundle: .module), forceSave: forceSave)
            }
            addLinkInEntry(link: link, module: module, itemId: itemId, entryId: entryId, destinationItemId: destinationItemId, destinationEntryId: destinationEntryId, forceSave: forceSave)
        case .value:
            guard canReadValue(of: itemId, in: destinationItemId) else { return }
            var entry = item[destinationEntryId]
            if entry.type != .number && entry.type != .decimal {
                entry.type = .number
                item[destinationEntryId] = entry
                save(updated: item, message: String(localized: "Change Value Type", bundle: .module), forceSave: forceSave)
            }
            addLinkInEntry(link: link, module: module, itemId: itemId, entryId: entryId, destinationItemId: destinationItemId, destinationEntryId: destinationEntryId, separator: "+", forceSave: forceSave)
        default:
            return
        }
        MasterRPGTips.recordContentLinked()
    }

    /// Unlinks an entry's dice, mirroring the `.dice` case of `add(link:...)`.
    /// The entry's value type is left as-is — only the link itself is removed.
    /// - Parameter forceSave: `true` from the sheet editor, which persists also during a game.
    @MainActor public func removeDice(itemId: UUID, entryId: UUID, forceSave: Bool) {
        guard let item = editModel(for: itemId) else { return }
        var entry = item[entryId]
        guard entry.diceId != nil else { return }
        entry.diceId = nil
        item[entryId] = entry
        save(updated: item, message: String(localized: "Remove Dice", bundle: .module), forceSave: forceSave)
    }

    public func canAddLink(module: NetworkModules, entryId: UUID?) -> Bool {
        (module == .value && entryId != nil) || module == .dice || module == .pdf || (module == .table && entryId != nil)
    }
    
    public func linkSelectionDestination(itemRowModel: ItemRowModel) -> any NavigationDestination {
        CharacterEditorRoute.linkSelection(itemRowModel)
    }
    
    @MainActor public func rowText(itemId: UUID, entry: any EntryDataAccessible) -> String {
        guard let item = editModel(for: itemId), let entry = entry as? ValueEntryModel else { return "" }
        return root.linkController.linkText(model: item, entry: entry)
    }
    
    /// Whether `parentFolder(itemId:)` resolved via the value-group hierarchy
    /// (`groupId` — e.g. an entry inside a "Skills" sub-group, whose owning
    /// character it can legitimately move back out to) as opposed to falling
    /// back to the unrelated item-list folder hierarchy (`parentId`). A value
    /// entry has nowhere valid to "move out" to when the only resolvable
    /// parent is a folder — see `SheetContextMenuMoveOutOfGroupButton` in `SheetContextMenuView.swift`.
    @MainActor func isValueGroupParent(itemId: UUID) -> Bool {
        (itemControllable.itemSync(for: itemId) as? Model)?.groupId != nil
    }
    
    public func quickEditorDestination(itemRowModel: ItemRowModel) -> any NavigationDestination {
        CharacterEditorRoute.quickEditor(itemRowModel.itemId)
    }
}

// MARK: - Grouping & Entry Type Helpers

extension EditController {
    /// - Parameter forceSave: `true` from the editor, which persists also during a game.
    @MainActor func add(selection: [WindowItemSelection], itemId: UUID, forceSave: Bool) {
        guard let item = editModel(for: itemId) else { return }
        item.photos <=> selection.map { $0.itemId }
        item.photoId <=> item.photos.first
        save(updated: item, message: String(localized: "Change Photo", bundle: .module), forceSave: forceSave)
    }
    
    /// - Parameter forceSave: `true` from the editor, which persists also during a game.
    @MainActor func add(diceId: UUID?, itemId: UUID, forceSave: Bool) {
        saveField(itemId: itemId, \.diceId, to: diceId, message: String(localized: "Change Dice", bundle: .module), forceSave: forceSave)
    }
    
    /// Clears the item's own dice. Unlike `removeDice(itemId:entryId:)`, which unlinks an entry's
    /// dice, this is the item-level `diceId`. Does nothing, and saves nothing, when there is none.
    @MainActor func removeDice(itemId: UUID) {
        guard let item = editModel(for: itemId), item.diceId != nil else { return }
        item.diceId = nil
        save(updated: item, message: String(localized: "Remove Dice", bundle: .module), forceSave: true)
    }

    /// Restores the rule `add(selection:)` keeps: the portrait (`photoId`) is the first photo of the list.
    /// - A portrait without a list gets the list `[photoId]`.
    /// - A list without a portrait gets its first photo as the portrait.
    /// Does nothing, and saves nothing, when both are set or both are empty.
    @MainActor func repairPhotoList(itemId: UUID) {
        guard let item = editModel(for: itemId) else { return }
        if let photoId = item.photoId {
            guard item.photos.isEmpty else { return }
            item.photos <=> [photoId]
        } else {
            guard let first = item.photos.first else { return }
            item.photoId = first
        }
        save(updated: item, message: String(localized: "Change Photo", bundle: .module), forceSave: true)
    }

    @MainActor func removePhotos(itemId: UUID) async {
        guard let item = editModel(for: itemId) else { return }
        item.photoId = nil
        item.photos.removeAll()
        save(updated: item, message: String(localized: "remove photos", bundle: .module), forceSave: true)
    }

    // `addNewGroup`, `convertToGroup`, `canBecomeGroup`, `groupFolders`, `parentFolder`,
    // `willDeleteChildren` and `isOrphanedHidden`/`willRepairOrphan`/`willRestore` are the
    // shared `GroupableModel`-constrained defaults. See CODE_AUDIT_EditItem §9.5,
    // CODE_AUDIT_Folder §9.9.

    
    /// The shared `attachAsGroup`. See CODE_AUDIT_Edit_Save §9.4.
    @MainActor func addItemAsGroup(itemId: UUID, groupId: UUID, forceSave: Bool) async -> UUID {
        attachAsGroup(itemId: itemId, groupId: groupId, forceSave: forceSave)
    }


    
    @MainActor func update(itemId: UUID, entryId: UUID, name: String, content: String, forceSave: Bool) {
        guard let item = editModel(for: itemId) else { return }
        let old = item[entryId].type
        let newType = termineType(content: content, currentType: old)
        if old != newType {
            item[entryId].type = newType
            save(updated: item, message: String(localized: "update value type", bundle: .module), forceSave: forceSave)
        }
        updateDefault(itemId: itemId, entryId: entryId, name: name, content: content, nameWithLink: true, forceSave: forceSave)
        updateGroupItem(itemId: itemId, entryId: entryId, name: name, content: content, forceSave: forceSave)
    }

    /// Internal (not `private`): shared with `create(name:content:)` in
    /// `EditController+InlineEditor.swift`. See CODE_AUDIT_Character §9.7.
    func termineType(content: String, currentType: ValueEntryModel.ValueType) -> ValueEntryModel.ValueType {
        guard currentType == .text else { return currentType }
        // Only a plain number makes a number entry. Text that merely uses number characters
        // ("5-10", "3/4", "1,2,3") is a range, a fraction or a list and stays text.
        // See CODE_AUDIT_22 §5.12.
        // Blank content keeps the type: clearing a text note must not turn it into a number entry
        // (which the sheet shows as "= 0 Error"). See CODE_AUDIT_28 §5.9.
        if content.allSatisfy(\.isWhitespace) { return currentType }
        if parseInteger(from: content) != nil { return .number }
        if parseDouble(from: content) != nil { return .decimal }
        return currentType
    }

    /// The locale the calculator evaluates in, so what is classified as a number is a number it can
    /// read. See CODE_AUDIT_23 §5.16.
    private static let calculatorLocale = Locale(identifier: "en_US")

    private func parseDouble(from string: String) -> Double? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        // `Double(_:format:)`/`Int(_:format:)` do prefix matching (e.g. "3.5" parses as
        // the Int 3, silently dropping ".5"), unlike the strict, allowsFloats-respecting
        // NumberFormatter this replaced. `wholeMatch(of:)` requires the entire string to
        // match, restoring that behavior.
        return trimmed.wholeMatch(of: FloatingPointFormatStyle<Double>(locale: Self.calculatorLocale))?.output
    }

    private func parseInteger(from string: String) -> Int? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // `IntegerFormatStyle`'s `wholeMatch` alone still accepts "3.5" (parsing the
        // integer prefix "3" and treating the match as complete), so explicitly reject
        // any decimal separator to keep the old `allowsFloats = false` semantics.
        let decimalSeparator = Self.calculatorLocale.decimalSeparator ?? "."
        guard !trimmed.contains(decimalSeparator) else { return nil }
        return trimmed.wholeMatch(of: IntegerFormatStyle<Int>(locale: Self.calculatorLocale))?.output
    }
}

// MARK: - EditControllable

extension EditController {
    /// Creates a new character value from a sheet built elsewhere (e.g. a
    /// generated table outcome, see `TableGenerationController`/
    /// `SimpleSheetEditingSession` in TableRPG/CoreRPG). `sheet` is a
    /// wrapping root whose own name is never user-editable — its one entry
    /// stands in as that editable "root" instead, and links to a nested
    /// sheet (that entry's own `entries.first`) holding the actual result
    /// entries: the wrapping entry's name/content become the new value's
    /// name/description, and the nested sheet's entries become the new
    /// value's own entries.
    @MainActor func addItem(sheet: SheetModel, forceSave: Bool) async -> UUID? {
        guard let wrapper = sheet.entries.first else { return nil }
        // Created with the fill's write policy. See CODE_AUDIT_Edit_Save §5.9.
        let itemId = await itemController.addNew(type: .character, forceSave: forceSave)
        guard let item = editModel(for: itemId) else { return nil }
        item.name = wrapper.name
        item.description = wrapper.description
        save(
            updated: item,
            message: String(localized: "Add from Generator", bundle: .module),
            forceSave: forceSave
        )
        for entry in wrapper.entries.first?.entries ?? [] {
            _ = insertEntry(itemId: itemId, name: entry.name, content: entry.description, position: .end, forceSave: forceSave)
        }
        // A level or height among the entries is the Character's, as for one read from a PDF. It is marked as read already,
        // so nothing would read it later.
        if let character = editModel(for: itemId) {
            character.takeSheetTraits { _ in nil }
            save(updated: character, message: String(localized: "Add from Generator", bundle: .module), forceSave: forceSave)
        }
        return itemId
    }
}


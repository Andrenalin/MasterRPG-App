// @copyright André Trettin

import CoreRPG
import DiceRPG
#if !os(tvOS)
import GeneratorRPG
#endif
import PdfRPG
import PhotoRPG
import TableRPG
import CoreData
import os.log
import SwiftUI

extension Logger {
    static let sheetTraits = Logger(subsystem: Logger.subsystem, category: "SheetTraits")
}

@MainActor @Observable
public final class CharacterRootModel {
    @MainActor init(tagController: TagController, diceRoot: DiceRootModel, generatorRoot: GeneratorRootModel? = nil, pdfRoot: PdfRootModel, photoRoot: PhotoRootModel, tableRoot: TableRootModel) {
        let config = ModuleConfiguration()
        self.config = config

        let navigationModel = ModuleNavigationModel()
        self.navigationModel = navigationModel
        let itemSelectionModel = ItemSelectionModel()
        self.itemSelectionModel = itemSelectionModel
        self.linkSelectionModel = config.linkSelectionModel
        self.removeEntryListModel = RemoveEntryListModel()

        let searchModel = SearchModel(tagController: tagController, module: config.module, categoryTags: config.categoryTags)
        self.searchModel = searchModel
        let listDisplayModel = ListDisplayModel()
        self.listDisplayModel = listDisplayModel

        self.diceRoot = diceRoot
        self.generatorRoot = generatorRoot
        self.pdfRoot = pdfRoot
        self.photoRoot = photoRoot
        self.tableRoot = tableRoot

        let itemController = ItemController(config: config)
        self.itemController = itemController
        self.exportController = ExportController(diceRoot: diceRoot, pdfRoot: pdfRoot, photoRoot: photoRoot, tableRoot: tableRoot, itemController: itemController)
        let searchController = SearchController(itemController: itemController)
        self.searchController = searchController
        self._viewController = ViewController(photoRoot: photoRoot)

        let folderListModel = FolderListModel(isSelectionMode: false, selection: [], navigationModel: navigationModel)
        let folderListController = FolderListController(listModel: folderListModel, listDisplayModel: listDisplayModel, itemControllable: itemController, searchRootControllable: SearchListController(searchController: searchController, searchModel: searchModel, listDisplayModel: listDisplayModel))
        self.folderListController = folderListController

        let folderLinkModel = FolderListModel(isSelectionMode: false, selection: [], navigationModel: navigationModel)
        let linkDisplayModel = listDisplayModel.newListDisplayModel
        let folderLinkController = FolderListController(listModel: folderLinkModel, listDisplayModel: linkDisplayModel, itemControllable: itemController, searchRootControllable: SearchLinkController(searchController: searchController, searchModel: searchModel.newSearchModel, listDisplayModel: linkDisplayModel))
        self.folderLinkController = folderLinkController

        self.editorLinkModel = EditorLinkModel(
            folderListController: folderLinkController,
            characterSelectionModel: ItemSelectionModel(selection: [], isSingleSelection: false, allowCollections: false, allowEntrySelection: true, onlyEntrySelection: true),
            diceSelectionModel: ItemSelectionModel(selection: [], isSingleSelection: false, allowCollections: true, allowEntrySelection: false),
            pdfSelectionModel: ItemSelectionModel(selection: [], isSingleSelection: false, allowCollections: true, allowEntrySelection: true),
            photoSelectionModel: ItemSelectionModel(selection: [], isSingleSelection: false, allowCollections: true, allowEntrySelection: false),
            tableSelectionModel: ItemSelectionModel(selection: [], isSingleSelection: false, allowCollections: false, allowEntrySelection: true, onlyEntrySelection: true),
            firstRow: [.value, .dice, .pdf, .photo, .table],
            selection: .value
        )
        self.openFileWindowModel = OpenFileWindowModel(windowId: NetworkModules.value.viewerWindowId, canShow: true) { DetailRoute.viewer($0) }
    }

    @MainActor public func setUp(context: NSManagedObjectContext?, rootManager: RootManager, adventureRootControllable: any RootExportControllable, linkRegisterController: LinkRegisterController) {
        rootController.rootManager = rootManager

        itemController.itemDataModel.dataController = context.map { DataController(context: $0, token: config.module.token) }
        itemController.itemDataModel.linkRegisterController = linkRegisterController

        exportController.hubControllable = adventureRootControllable
        editController.editorModel.sheetRootModel = SheetRootModel(
            rootManager: rootManager,
            linkControllable: linkController,
            sheetControllable: sheetController,
            itemId: UUID(),
            isEditor: true,
            editorModel: editController.editorModel.sheetEditorModel
        )
        // `gameSheetRootModel` (the live game view's persistent counterpart) is
        // deliberately not created here — it only exists while an actual game
        // view is on screen. See `ViewerRootView.gameSheetRootModel`, which
        // creates and stores it lazily, and `GameController.resetGameState()`,
        // which clears it again when the game ends.
        editorLinkModel.rootManager = rootManager

        syncTask?.cancel()
        traitsTask?.cancel()
        if let dataControllable = itemController.itemDataModel.dataController, let context {
            let controller = EntitySyncDataController(context: context, dataControllable: dataControllable, itemController: itemController, entity: RPGValue.entity())
            syncDataController = controller
            let loading = controller.start()
            syncTask = loading
            let itemDataModel = itemController.itemDataModel
            traitsTask = Task { [weak self] in
                await loading.value
                // Now, and whenever Characters come in: from a package, a player or another device with an older app.
                for await _ in Observations({ itemDataModel.items.count }) {
                    // What comes in together is read once.
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled else { return }
                    await self?.readSheetTraits()
                }
            }
        }
    }

    /// Gives every item stored without a level and a body height those its sheet says, once. A Character from before it
    /// had these properties, from an older package or imported from another app.
    public func readSheetTraits() async {
        guard let dataController = itemController.itemDataModel.dataController as? DataController else { return }
        do {
            // What an import has just queued is read too.
            try await dataController.flushPendingOperations()
            let ids = try await dataController.idsWithoutTraits()
            guard !ids.isEmpty else { return }
            var read: [UUID: (level: String, bodyHeight: String)] = [:]
            for id in ids {
                // Cancelled when the store is swapped: what follows would go to the old one.
                try Task.checkCancellation()
                // The library's copy: a game's one carries damage that stays in the game.
                var model = itemController.itemSync(for: id, noGame: true)
                if model == nil { model = await itemController.item(for: id) }
                guard let model else { continue }
                var groups: [UUID: ValueModel] = [:]
                var owners = [model]
                // The groups of the sheet, and theirs.
                for _ in 0..<2 {
                    var found: [ValueModel] = []
                    for groupId in owners.flatMap(\.entries).compactMap(\.valueId) where groups[groupId] == nil {
                        guard let group = await itemController.item(for: groupId) else { continue }
                        groups[groupId] = group
                        found.append(group)
                    }
                    owners = found
                }
                model.readSheetTraits { groups[$0] }
                read[id] = (model.level_.rawValue, model.bodyHeight_.rawValue)
            }
            try Task.checkCancellation()
            try await dataController.storeTraits(read)
        } catch is CancellationError {
            // Read again by whoever cancelled.
        } catch {
            // Still unread: the next launch tries again.
            Logger.sheetTraits.error("reading level and body height failed: \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
        }
    }

    let diceRoot: DiceRootModel
    let generatorRoot: GeneratorRootModel?
    let pdfRoot: PdfRootModel
    let photoRoot: PhotoRootModel
    let tableRoot: TableRootModel
#if !os(tvOS)
    /// The Rules "New Character from Rule" follows, handed in by the Rule module; `nil` offers no generator.
    @ObservationIgnored public var ruleProvider: (any CharacterCreationRuleProviding)?
#endif

    public let config: ModuleConfiguration
    @MainActor public var navigationModel: ModuleNavigationModel
    @ObservationIgnored public var itemSelectionModel: ItemSelectionModel
    @ObservationIgnored public var linkSelectionModel: ItemSelectionModel
    public let removeEntryListModel: RemoveEntryListModel

    public let listDisplayModel: ListDisplayModel
    let searchModel: SearchModel

    let itemController: ItemController
    @ObservationIgnored lazy var linkController: LinkController = {
        LinkController(root: self, diceRoot: diceRoot, pdfRoot: pdfRoot, photoRoot: photoRoot, tableRoot: tableRoot, itemController: itemController)
    }()
    @ObservationIgnored lazy var sheetController: SheetController = {
        SheetController(itemController: itemController, linkController: linkController)
    }()
    @ObservationIgnored lazy var editController: EditController = {
        EditController(root: self, itemController: itemController, tagController: searchModel.tagController)
    }()
    @ObservationIgnored var exportController: ExportController
    @ObservationIgnored lazy var gameController: GameController = {
        GameController(root: self, diceRoot: diceRoot, photoRoot: photoRoot, tableRoot: tableRoot, itemController: itemController, exportController: exportController)
    }()
    @ObservationIgnored lazy var importController: ImportController = {
        ImportController(itemController: itemController, editController: editController)
    }()
    @ObservationIgnored var searchController: SearchController

    @MainActor @ObservationIgnored public lazy var rootController: ItemRootController = {
        ItemRootController(
            rootManager: nil,
            config: config,
            navigationModel: navigationModel,
            inspectorEditorLinkModel: editorLinkModel,
            openFileWindowModel: openFileWindowModel,
            itemSelectionModel: itemSelectionModel,
            removeEntryListModel: removeEntryListModel,
            cacheControllable: nil,
            editControllable: editController,
            exportControllable: exportController,
            gameControllable: gameController,
            importControllable: importController,
            itemControllable: itemController,
            linkControllable: linkController,
            folderListControllable: folderListController,
            folderLinkControllable: folderLinkController,
            searchControllable: searchController,
            sheetControllable: sheetController,
            viewControllable: _viewController
        )
    }()
    @ObservationIgnored private let _viewController: ViewController
    public var viewController: ViewController { _viewController }

    @ObservationIgnored let folderListController: FolderListController
    @ObservationIgnored let folderLinkController: FolderListController

    @ObservationIgnored var syncDataController: EntitySyncDataController?
    @ObservationIgnored var syncTask: Task<Void, Never>?
    @ObservationIgnored var traitsTask: Task<Void, Never>?

    @MainActor @ObservationIgnored let editorLinkModel: EditorLinkModel
    @MainActor @ObservationIgnored public let openFileWindowModel: OpenFileWindowModel
}

@MainActor
extension CharacterRootModel: ItemRootControllable {
    @MainActor public var currentSelectedItemId: UUID? { folderListController.listModel.selectedItemId }

    public var rootManager: RootManager? { rootController.rootManager }
    public var configurable: any ModuleConfigurable { config }
    public var cacheControllable: (any ImageCacheControllable)? { nil }
    public var editControllable: any EditControllable { editController }
    public var folderListControllable: any FolderListControllable { folderListController }
    public var folderLinkControllable: any FolderListControllable { folderLinkController }
    public var inspectorEditorLinkModel: EditorLinkModel? { editorLinkModel }
    public var sheetControllable: any SheetControllable { sheetController }
    public var viewControllable: any ViewControllable { viewController }
}

extension CharacterRootModel {
    public var exportControllable: any ExportControllable {
        exportController as ExportControllable
    }
    public var importControllable: any ImportControllable {
        importController as ImportControllable
    }
    public var gameControllable: any GameControllable {
        gameController
    }
    @MainActor public var itemControllable: any ItemControllable {
        itemController
    }
    public var searchControllable: any SearchControllable { searchController }
    public var valueGameControllable: any (GameControllable & ValueGameStorable) {
        gameController
    }
}

// MARK: - Game Sheet

extension CharacterRootModel {
    /// Eagerly resolves (creating if needed) the live game view's persistent
    /// sheet slot for `itemId`, so `ReaderSheetView` finds it already in place
    /// when the character panel first renders instead of racing its own
    /// `onChange`-driven lazy creation. Called once at game join — see
    /// `GameController.startGame(for:)`. Cleared again in
    /// `GameController.resetGameState()` when the game ends.
    /// The shared `resolveGameSheetRootModel(for:)` builds it. See CODE_AUDIT_Edit_Save §8.5.
    @MainActor func startGameSheetRootModel(itemId: UUID) {
        _ = resolveGameSheetRootModel(for: itemId)
    }
}

// MARK: - Actions

extension CharacterRootModel {
    public func checkFolders(reportModel: ValidateRepairModel) async {
        // Localized: the report showed this title in English in every language. See CODE_AUDIT_29 §8.3.
        reportModel.update(section: String(localized: "Validating Character Data", bundle: .module))
        editController.repairCharacterConstraints()

        let groupItemIds = await groupItemIds()
        for id in itemController.itemDataModel.items {
            guard let model = await itemController.item(for: id), isRepairable(model) else { continue }
            var entries: [ValueEntryModel] = []
            for entry in model.entries {
                guard let valueId = entry.valueId, let value = await itemController.item(for: valueId) else {
                    entries.append(entry)
                    continue
                }
                if let valueItem = editController.editModel(for: valueId) {
                    let before = (valueItem.groupId, valueItem.parentId, valueItem.displayState)
                    valueItem.groupId <=> model.id
                    // Only clear parentId if it was used as the group reference (Phase 2 data).
                    // A real folder parentId (pointing to a folder, not the group owner) must be kept.
                    if valueItem.parentId == model.id {
                        valueItem.parentId = nil
                    }
                    valueItem.displayState <=> DisplayStateMask.groupHidden.rawValue
                    // Only a changed group item is saved, so a repair run does not move the sync
                    // clocks of unchanged data. See CODE_AUDIT_23 §5.21.
                    if (valueItem.groupId, valueItem.parentId, valueItem.displayState) != before {
                        editController.save(updated: valueItem, message: String(localized: "Repaired Subvalues", bundle: .module), forceSave: true)
                    }
                }

                if !value.tags.isEmpty {
                    editController.reset(tags: [], itemId: valueId, forceSave: true)
                }
                // A group item is shown through its entry; the sheet shows neither its dice nor its
                // photo (see SheetController), so a leftover one is dropped.
                if value.photoId != nil || !value.photos.isEmpty {
                    await editController.removePhotos(itemId: valueId)
                }
                if value.diceId != nil {
                    editController.removeDice(itemId: valueId)
                }

                // The entry shows the group item's name as plain text. Comparing it with the raw name
                // (a markdown link for table-generated items) never matches what is written here,
                // so every repair rewrote the entry and moved its sync clock.
                let linkFreeName = value.name.withoutLink()
                var updatedEntry = entry
                if entry.name != linkFreeName {
                    updatedEntry.name = linkFreeName
                    updatedEntry.content = value.description
                }
                // A group has no number of its own. A number or decimal type left over from the entry it
                // was converted from made the inspector show "= 0 Error". `reset(valueType:)` only
                // writes a changed type, so a repeated run leaves the entry's sync clock alone.
                if updatedEntry.type == .number || updatedEntry.type == .decimal {
                    updatedEntry.reset(valueType: .text)
                }
                entries.append(updatedEntry)
            }
            if model.entries != entries {
                guard let item = editController.editModel(for: id) else { continue }
                item.entries = entries
                editController.save(updated: item, message: String(localized: "update entries", bundle: .module), forceSave: true)
            }
            if !groupItemIds.contains(model.id) {
                editController.repairPhotoList(itemId: model.id)
            }
            // No item-level dice is assigned here: one the user removed stays removed, and a group
            // item must stay without a dice anyway. See CODE_AUDIT_26 §5.107.
        }

        // A group no entry points to any more (left behind by an import before the fix in
        // ImportControllable.removeStaleGroups) is hidden and reachable by nobody.
        await removeStaleGroups()

        let cc = ConvertController(itemController: itemController, editController: editController)
        await cc.repairHiddenAndFolders(reportModel: reportModel)
    }

    /// Items the repair looks at: neither hidden everywhere nor a special-category item.
    private func isRepairable(_ model: ValueModel) -> Bool {
        !model.isHidden && model.specialCategory == false
    }

    /// The items that are a group: every item an entry of a repairable item points to with
    /// `valueId`. Collected up front, because the repair visits an item before or after its owner.
    private func groupItemIds() async -> Set<UUID> {
        var ids: Set<UUID> = []
        for id in itemController.itemDataModel.items {
            guard let model = await itemController.item(for: id), isRepairable(model) else { continue }
            ids.formUnion(model.entries.compactMap(\.valueId))
        }
        return ids
    }

}

#if !os(tvOS)
extension CharacterRootModel {
    /// The reference Character as the words and the order the import adds to its common ones;
    /// `nil` without a reference.
    @MainActor
    func importTemplate(referenceId: UUID?) -> CharacterTemplate? {
        guard let referenceId, let reference = itemController.itemSync(for: referenceId) else { return nil }
        return CharacterTemplateBuilder.build(from: reference, resolve: { [itemController] in itemController.itemSync(for: $0) }).template
    }

    /// The name of the Character `itemId`; empty when there is none. Shown where a Character is chosen as a template.
    @MainActor
    public func templateName(for itemId: UUID) -> String {
        itemController.itemSync(for: itemId)?.name ?? ""
    }

    /// The real modules behind "New Character from PDF": the PDF module's text and portrait, the
    /// Table and Dice modules for the model's tools, and this module's save.
    @MainActor
    var pdfImportSteps: CharacterPdfImportSteps {
        // What the last saves did, for the steps after them.
        let saved = CharacterImportSavedLog()
        return CharacterPdfImportSteps(
            source: { [weak self, pdfRoot] pdfId, referenceId in
                // The reference's entry names are also words the reader knows as labels.
                let names = self?.importTemplate(referenceId: referenceId)?.sections.flatMap { $0.entries.map(\.name) } ?? []
                return try await pdfRoot.sourceContent(for: pdfId, knownLabels: names)
            },
            read: { [weak self, tableRoot, diceRoot] content, referenceId, chooser in
                // The reference Character's words and order come on top of the common word list.
                let template = self?.importTemplate(referenceId: referenceId)
                return await CharacterSheetImport.result(
                    from: content.pairs,
                    template: template,
                    tableLookup: CharacterTableImportLookup(tableRoot: tableRoot),
                    tableChooser: chooser,
                    diceLookup: CharacterDiceImportLookup(diceRoot: diceRoot)
                )
            },
            save: { [weak self] result, name, portrait in
                guard let self else { return UUID() }
                let character = await editController.importCharacter(
                    result: result, name: name, portraitData: portrait, reuses: PdfImportSettings.reusesExisting,
                    requiresMatchingValues: true
                )
                saved.origins[character.id] = character.origin
                return character.id
            },
            name: { [weak self] id in self?.itemController.itemSync(for: id)?.name ?? "" },
            describe: { [weak self] id, content in
                // What the library had already keeps its description and tags.
                guard let self, saved.origins[id]?.isMade != false else { return }
                // A sheet is not on one page: the note says where the Character comes from, not a page.
                let photos = itemController.itemSync(for: id)?.photoId.map { [($0, nil as Int?)] } ?? []
                await ImportedSummaryExtractor.run(
                    summaryGroups(photos: photos, characters: [ImportedSummaryExtractor.Item(id: id)]),
                    pdfName: content.name, language: content.language
                )
            },
            origin: { id in saved.origins[id] ?? .made },
            pdfName: { [pdfRoot] id in pdfRoot.pdfName(of: id) },
            page: { [pdfRoot] id, number in
                await pdfRoot.pageSnapshot(of: id, pageNumber: number, longSide: PdfPageSnapshot.runLongSide)
            }
        )
    }
}

/// What "New Character from PDF" saved, by the id it gave back.
@MainActor
private final class CharacterImportSavedLog {
    var origins: [UUID: ImportOrigin] = [:]
}

// MARK: - Stat blocks of an adventure

/// A creature or person of an adventure, read from its stat block, to be saved as a Character.
public struct CharacterFromStatBlock: Sendable {
    public init(key: Int, name: String, description: String, result: CharacterImportResult, portraitData: Data?, hasOwnName: Bool = true) {
        self.hasOwnName = hasOwnName
        self.key = key
        self.name = name
        self.description = description
        self.result = result
        self.portraitData = portraitData
    }

    /// Tells the caller which Character is meant (the index of the stat block).
    public let key: Int
    public let name: String
    public let description: String
    public let result: CharacterImportResult
    public let portraitData: Data?
    /// `false` for a made-up name ("Creature on page 5"), which says nothing about who it is.
    public let hasOwnName: Bool
}

extension CharacterRootModel {
    /// Saves the creatures and persons of an adventure as Characters, in the library also during a game: their entries are the
    /// values of the stat block, their description the text no entry took, their portrait the picture of the PDF. Several
    /// Characters go into a folder named `folderName` (the PDF). Nothing is saved before this call.
    /// - Parameter systemFolder: the folder of a game system (a rulebook). Only a Character in a folder of this name is used
    ///   again, and all that are made go into it, a lone one too; `folderName` is not used then.
    /// - Returns: the folder they went into (`nil` for a lone Character) and the id of each Character, by the `key` of its
    ///   block; `progress` is told Character by Character.
    @MainActor
    func saveStatBlocks(
        _ blocks: [CharacterFromStatBlock], folderName: String, reuses: Bool = false, systemFolder: String? = nil,
        progress: AdventurePdfProgressHandler? = nil
    ) async -> (folder: ValueModel?, ids: [Int: UUID], saved: [Int: CharacterImportSaved]) {
        guard !blocks.isEmpty else { return (nil, [:], [:]) }
        var saved: [Int: CharacterImportSaved] = [:]
        var made: [UUID] = []
        // The Characters and Photos of this import: it does not take one of its own for one of the library.
        var used = Set<UUID>()
        // A monster of the same name of another system is another monster: only one in this system's folder stands for a new one.
        let systemFolderIds = reuses ? systemFolder.map(characterFolders(named:)) ?? [] : []
        if reuses, systemFolder != nil {
            used.formUnion(itemController.itemDataModel.items.filter { id in
                itemController.itemSync(for: id, noGame: true)?.parentId.map(systemFolderIds.contains) != true
            })
        }
        progress?(AdventurePdfProgress(step: .savingPictures, completed: 0, total: blocks.count))
        for (done, block) in blocks.enumerated() {
            let character = await editController.importCharacter(
                result: block.result, name: block.name, hasOwnName: block.hasOwnName, portraitData: block.portraitData,
                description: block.description, category: .monster, reuses: reuses, excluding: used
            )
            used.insert(character.id)
            if let photoId = character.photoId { used.insert(photoId) }
            saved[block.key] = character
            if character.origin.isMade { made.append(character.id) }
            progress?(AdventurePdfProgress(step: .savingPictures, completed: done + 1, total: blocks.count))
        }
        // Only what was made goes into the folder of the import, which for a system is the one it has already.
        var folder = systemFolderIds.first.flatMap { itemController.itemSync(for: $0, noGame: true) }
        if folder == nil, systemFolder == nil ? made.count > 1 : !made.isEmpty {
            let trimmed = (systemFolder ?? folderName).trimmingCharacters(in: .whitespacesAndNewlines)
            let model = ValueModel(id: UUID(), name: trimmed.isEmpty ? String(localized: "Monsters & NPCs from PDF", bundle: .module) : trimmed, category: .folder)
            itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
            folder = model
        }
        if let folder {
            for id in made {
                editController.addItem(itemId: id, parentId: folder.id)
            }
        }
        return (folder, saved.mapValues(\.id), saved)
    }

    /// The folders of the Characters named `name`.
    @MainActor
    private func characterFolders(named name: String) -> [UUID] {
        let wanted = ImportMatcher.normalizedName(name)
        return itemController.itemDataModel.items.filter { id in
            guard let item = itemController.itemSync(for: id, noGame: true), item.isFolder, !item.isHidden else { return false }
            return ImportMatcher.normalizedName(item.name) == wanted
        }
    }
}
#endif

extension CharacterRootModel {
    @MainActor
    public var valueActions: ValueActions {
        ValueActions(
            id: .object(ObjectIdentifier(self)),
            quickCharacter: editController.generateQuickCharacter(name:photoId:),
            cloneCharacter: editController.cloneCharacter(itemId:photoId:)
        )
    }
}

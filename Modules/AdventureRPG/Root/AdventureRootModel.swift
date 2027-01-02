// @copyright André Trettin

import AudioRPG
import CharacterRPG
import CoreRPG
import CoreData
import DiceRPG
#if !os(tvOS)
import GeneratorRPG
#endif
import MapRPG
import PdfRPG
import PhotoRPG
import RuleRPG
import SpaceRPG
import SwiftUI
import TableRPG
import WeatherRPG

@MainActor @Observable
public final class AdventureRootModel {

    @MainActor
    init(tagController: TagController, audioRoot: AudioRootModel, diceRoot: DiceRootModel, generatorRoot: GeneratorRootModel?, mapRoot: MapRootModel, pdfRoot: PdfRootModel, photoRoot: PhotoRootModel, ruleRoot: RuleRootModel, spaceRoot: SpaceRootModel, tableRoot: TableRootModel, characterRoot: CharacterRootModel, weatherRoot: WeatherRootModel) {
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

        self.audioRoot = audioRoot
        self.diceRoot = diceRoot
        self.generatorRoot = generatorRoot
        self.mapRoot = mapRoot
        self.pdfRoot = pdfRoot
        self.photoRoot = photoRoot
        self.ruleRoot = ruleRoot
        self.spaceRoot = spaceRoot
        self.tableRoot = tableRoot
        self.characterRoot = characterRoot
        self.weatherRoot = weatherRoot

        let itemController = ItemController(config: config)
        self.itemController = itemController
        let sheetController = SheetController(itemController: itemController)
        self.sheetController = sheetController
        let linkController = LinkController(itemController: itemController)
        self.linkController = linkController
        let searchController = SearchController(itemController: itemController)
        self.searchController = searchController
        self._viewController = ViewController()

        let folderListDisplayModel = ListDisplayModel(displayMode: .compact)
        let folderListModel = FolderListModel(isSelectionMode: false, selection: [], navigationModel: navigationModel)
        let folderListController = FolderListController(listModel: folderListModel, listDisplayModel: folderListDisplayModel, itemControllable: itemController, searchRootControllable: SearchListController(searchController: searchController, searchModel: searchModel, listDisplayModel: folderListDisplayModel))
        self.folderListController = folderListController

        let folderLinkDisplayModel = ListDisplayModel(displayMode: .compact)
        let folderLinkModel = FolderListModel(isSelectionMode: false, selection: [], navigationModel: navigationModel)
        let folderLinkController = FolderListController(listModel: folderLinkModel, listDisplayModel: folderLinkDisplayModel, itemControllable: itemController, searchRootControllable: SearchLinkController(searchController: searchController, searchModel: searchModel.newSearchModel, listDisplayModel: folderLinkDisplayModel))
        self.folderLinkController = folderLinkController

        // Every call below differs only in `allowEntrySelection` — see CODE_AUDIT §9.6.
        func multiSelection(allowEntrySelection: Bool) -> ItemSelectionModel {
            ItemSelectionModel(selection: [], isSingleSelection: false, allowCollections: true, allowEntrySelection: allowEntrySelection)
        }
        self.editorLinkModel = EditorLinkModel(
            folderListController: folderLinkController,
            adventureSelectionModel: multiSelection(allowEntrySelection: true),
            audioSelectionModel: multiSelection(allowEntrySelection: false),
            characterSelectionModel: multiSelection(allowEntrySelection: false),
            diceSelectionModel: multiSelection(allowEntrySelection: false),
            mapSelectionModel: multiSelection(allowEntrySelection: true),
            pdfSelectionModel: multiSelection(allowEntrySelection: true),
            photoSelectionModel: multiSelection(allowEntrySelection: false),
            ruleSelectionModel: multiSelection(allowEntrySelection: true),
            spaceSelectionModel: multiSelection(allowEntrySelection: false),
            tableSelectionModel: multiSelection(allowEntrySelection: true),
            weatherSelectionModel: multiSelection(allowEntrySelection: false),
            firstRow: [.adventure, .map, .value, .rule, .table, .weather],
            secondRow: [.audio, .dice, .pdf, .photo, .space],
            selection: .map
        )
        self.playerLinkModel = EditorLinkModel(
            folderListController: folderLinkController,
            audioSelectionModel: multiSelection(allowEntrySelection: false),
            characterSelectionModel: multiSelection(allowEntrySelection: false),
            diceSelectionModel: multiSelection(allowEntrySelection: false),
            pdfSelectionModel: multiSelection(allowEntrySelection: false),
            photoSelectionModel: multiSelection(allowEntrySelection: false),
            spaceSelectionModel: multiSelection(allowEntrySelection: false),
            tableSelectionModel: multiSelection(allowEntrySelection: true),
            firstRow: [.table, .pdf, .audio, .photo, .space, .dice],
            secondRow: [],
            selection: .table
        )
        self.openFileWindowModel = OpenFileWindowModel(windowId: NetworkModules.adventure.viewerWindowId, canShow: true) { DetailRoute.viewer($0) }
    }

    @MainActor public func setUp(root: RootManager, context: NSManagedObjectContext?) {
        let linkRegisterController = LinkRegisterController(root: root)
        linkRegisterController.setup(context: context)

        itemController.itemDataModel.dataController = context.map { DataController(context: $0, token: config.module.token) }
        itemController.itemDataModel.linkRegisterController = linkRegisterController

        linkController.rootManager = root
        exportController.rootManager = root
        rootController.rootManager = root

        editController.editorModel.sheetRootModel = SheetRootModel(
            rootManager: root,
            linkControllable: linkController,
            sheetControllable: sheetController,
            itemId: UUID(),
            isEditor: true,
            editorModel: editController.editorModel.sheetEditorModel
        )
        editorLinkModel.rootManager = root
        playerLinkModel.rootManager = root

        audioRoot.setUp(context: context, rootManager: root, adventureRootControllable: self, linkRegisterController: linkRegisterController)
        diceRoot.setUp(context: context, rootManager: root, adventureRootControllable: self, linkRegisterController: linkRegisterController)
        pdfRoot.setUp(context: context, rootManager: root, adventureRootControllable: self, linkRegisterController: linkRegisterController)
        photoRoot.setUp(context: context, rootManager: root, adventureRootControllable: self, linkRegisterController: linkRegisterController)
        ruleRoot.setUp(context: context, rootManager: root, adventureRootControllable: self, linkRegisterController: linkRegisterController)
        spaceRoot.setUp(context: context, rootManager: root, adventureRootControllable: self, linkRegisterController: linkRegisterController)
        weatherRoot.setUp(context: context, rootManager: root, adventureRootControllable: self, linkRegisterController: linkRegisterController)
        tableRoot.setUp(context: context, rootManager: root, adventureRootControllable: self, linkRegisterController: linkRegisterController)
        characterRoot.setUp(context: context, rootManager: root, adventureRootControllable: self, linkRegisterController: linkRegisterController)
        mapRoot.setUp(context: context, rootManager: root, adventureRootControllable: self, linkRegisterController: linkRegisterController)
#if !os(tvOS)
        connectWorldChronicle()
        generatorRoot?.setUp(context: context, rootManager: root, adventureRootControllable: self, linkRegisterController: linkRegisterController)
#endif

        syncTask?.cancel()
        if let dataControllable = itemController.itemDataModel.dataController, let context {
            let controller = EntitySyncDataController(context: context, dataControllable: dataControllable, itemController: itemController, entity: RPGAdventure.entity())
            syncDataController = controller
            syncTask = controller.start()
        }
    }

    let audioRoot: AudioRootModel
    let diceRoot: DiceRootModel
    let generatorRoot: GeneratorRootModel?
    let mapRoot: MapRootModel
    let pdfRoot: PdfRootModel
    let photoRoot: PhotoRootModel
    let ruleRoot: RuleRootModel
    let spaceRoot: SpaceRootModel
    let tableRoot: TableRootModel
    let characterRoot: CharacterRootModel
    let weatherRoot: WeatherRootModel

#if !os(tvOS)
    /// "New Adventure from PDF": choosing the PDF, reading it and reviewing the result. The list's menu starts it; the screen
    /// (a full screen cover on iOS, a window on macOS and visionOS) shows it.
    @ObservationIgnored lazy var pdfImport = AdventurePdfImportModel(steps: pdfImportSteps)

    /// "Extract Information" on what a PDF import made. Tests replace it: the real one asks the on-device model.
    @ObservationIgnored var describeImport: @MainActor (
        _ groups: [ImportedSummaryExtractor.Group], _ pdfName: String, _ language: OutputLanguage,
        _ progress: (Int, Int) -> Void, _ starting: (ImportedSummaryExtractor.Item, Int, Int) -> Void
    ) async -> Void = { groups, pdfName, language, progress, starting in
        await ImportedSummaryExtractor.run(groups, pdfName: pdfName, language: language, progress: progress, starting: starting)
    }
#endif

    public let config: ModuleConfiguration
    @MainActor public var navigationModel: ModuleNavigationModel
    @ObservationIgnored public var itemSelectionModel: ItemSelectionModel
    @ObservationIgnored public var linkSelectionModel: ItemSelectionModel
    public let removeEntryListModel: RemoveEntryListModel

    public let listDisplayModel: ListDisplayModel
    let searchModel: SearchModel

    let itemController: ItemController
    @ObservationIgnored var linkController: LinkController
    let sheetController: SheetController
    @ObservationIgnored lazy var editController: EditController = {
        EditController(itemController: itemController, tagController: searchModel.tagController)
    }()
    @ObservationIgnored lazy var exportController: ExportController = {
        ExportController(root: self, itemController: itemController)
    }()
    @ObservationIgnored lazy var importController: ImportController = {
        ImportController(root: self, itemController: itemController)
    }()
    @ObservationIgnored lazy var gameController: GameController = {
        GameController(root: self, itemController: itemController, exportController: exportController)
    }()
    @ObservationIgnored var searchController: SearchController

    // Aligns with the other 10 modules' root models: there's no separate optional-storage
    // force-unwrapped accessor here, just the shared `ItemControllable.linkRegisterController`
    // default (CODE_AUDIT §5.5), which fails with a diagnostic message instead of a bare `!`
    // if read before `setUp(root:context:)` runs.
    @ObservationIgnored var linkRegisterController: LinkRegisterController { itemController.linkRegisterController }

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

    @MainActor @ObservationIgnored let editorLinkModel: EditorLinkModel
    @MainActor @ObservationIgnored let playerLinkModel: EditorLinkModel
    @MainActor @ObservationIgnored public let openFileWindowModel: OpenFileWindowModel

    /// Chooses the adventure the Game screen starts with. The game root (GameRPG, which depends
    /// on this module and not the other way round) installs it. The "Start Adventure Game"
    /// intent calls it instead of putting the modules into game mode itself: only a started game
    /// may do that, otherwise every later edit goes to game memory only. Returns `false` when
    /// the adventure cannot be chosen now (a game is running or starting) or nobody installed the
    /// hook. See CODE_AUDIT §5.1.
    @MainActor @ObservationIgnored public var selectAdventureForGame: (@MainActor (UUID) -> Bool)?
}

@MainActor
extension AdventureRootModel: ItemRootControllable {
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

@MainActor
extension AdventureRootModel: RootExportControllable {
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
    public var adventureGameControllable: any (GameControllable & AdventureStoreGameable) {
        gameController
    }

    public var linkControllable: any LinkControllable {
        linkController as LinkControllable
    }
    public var searchControllable: any SearchControllable {
        searchController
    }
}

@MainActor
extension AdventureRootModel {
    /// Empties the database, module by module, then the links and tags.
    ///
    /// - Returns: `false` when a module's rows could not be deleted. It stops there, so that what
    ///   is left keeps its links and tags.
    @discardableResult
    public func resetData() async -> Bool {
        guard await itemController.resetData() else { return false }
        for root in siblingModuleRoots {
            guard await root.itemControllable.resetData() else { return false }
        }
        // The generator has its own store and is not a sibling root; "Reset Data" left its items
        // behind while every other module was empty. See CODE_AUDIT_29 §5.12.
        #if !os(tvOS)
        if let generatorRoot {
            guard await generatorRoot.itemControllable.resetData() else { return false }
        }
        #endif
        await linkRegisterController.resetData()
        await searchModel.tagController.resetData()
        return true
    }

    @Sendable public func save() async {
        // Flush all module pending operations into the shared context without saving yet.
        for root in siblingModuleRoots {
            await root.itemControllable.flushPendingOperations()
        }
        #if !os(tvOS)
        await generatorRoot?.itemControllable.flushPendingOperations()
        #endif
        // Save the flushed item edits *before* the link/tag saves below: each of those
        // runs its own `context.save()`/`rollback()` on the same shared context, and a
        // link or tag save failure (disk full, mirrored-store validation) must not roll
        // back every other module's already-flushed edits along with it. Saving the item
        // context first means a later rollback only reverts the link/tag mutations still
        // pending in the context, not edits already committed to disk. See
        // CODE_AUDIT_17 §5.5.
        await itemController.save()
        // Failures are logged and the pending sets restored for the next save.
        try? await linkRegisterController.savePendingLinks()
        try? await searchModel.tagController.savePendingTags()
    }

    /// Flushes a reviewed partial import and surfaces persistence failures to the caller.
    /// External import uses this boundary so it can roll back newly installed attachments when
    /// the consolidated Core Data save fails.
    @Sendable public func saveExternalImport() async throws {
        for root in siblingModuleRoots {
            try await root.itemControllable.dataControllable?.flushPendingOperations()
        }
        #if !os(tvOS)
        try await generatorRoot?.itemControllable.dataControllable?.flushPendingOperations()
        #endif
        // Items first, as in `save()`: the item save is the import's commit point and its
        // failure is thrown so the review session rolls back. A link/tag save failing after
        // that only rolls back its own derived rows (the flushed import is already on disk),
        // and its pending set is restored and retried by the next periodic save, so it must
        // not report the committed import as failed. See CODE_AUDIT_18 §5.4.
        try await itemController.dataControllable?.save()
        try? await linkRegisterController.savePendingLinks()
        try? await searchModel.tagController.savePendingTags()
        AppIntentContentInvalidator.invalidate()
    }

    // `validate()` (the `StoreManipulable` requirement this type used to conform to) and the
    // fire-and-forget `Task` it launched were removed — repo-wide search found zero callers.
    // The real "Validate Folders" UI flow goes through `ValidateRepairController.start()`
    // (RolePlayGameKit), which calls `checkFolders(reportModel:)`/`validateLinks(reportModel:)`
    // directly per module and is properly cancellable — this method was dead, superseded
    // code, not reachable, live behavior. See CODE_AUDIT §3.2.
}

// MARK: - Game

public extension AdventureRootModel {
    @MainActor func startGame() {
        itemController.itemDataModel.isGameMode = true
        for root in siblingModuleRoots {
            root.itemControllable.itemDataModel.isGameMode = true
        }
    }

    @MainActor func networkTitle(for id: UUID) -> String {
        itemController.itemOrEmpty(for: id).name
    }

    @MainActor func titleImage(for id: UUID?) async -> AKImage? {
        guard let id else { return nil }
        let (image, _) = await photoRoot.fetchPhotoImage(for: itemController.itemOrEmpty(for: id).photoId, useGame: false) ?? (nil, 0.0)
        return image
    }
}


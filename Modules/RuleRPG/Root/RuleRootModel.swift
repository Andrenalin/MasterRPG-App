// @copyright André Trettin

import CharacterRPG
import CoreData
import CoreRPG
import Observation
import os.log
import PdfRPG
import PhotoRPG
import TableRPG

@MainActor @Observable
public final class RuleRootModel {
    /// - Parameters:
    ///   - pdfRoot: reads the PDF of "New Rule from PDF".
    ///   - tableRoot: saves its Tables.
    ///   - characterRoot: saves its Characters.
    ///   - photoRoot: keeps their portraits. Without all four, the menu entry is not offered (previews, tests).
    @MainActor
    init(
        tagController: TagController, pdfRoot: PdfRootModel? = nil, tableRoot: TableRootModel? = nil,
        characterRoot: CharacterRootModel? = nil, photoRoot: PhotoRootModel? = nil
    ) {
        self.pdfRoot = pdfRoot
        self.tableRoot = tableRoot
        self.characterRoot = characterRoot
        self.photoRoot = photoRoot
        let config = ModuleConfiguration()
        self.config = config

        let navigationModel = ModuleNavigationModel()
        self.navigationModel = navigationModel
        itemSelectionModel = ItemSelectionModel()
        linkSelectionModel = config.linkSelectionModel
        removeEntryListModel = RemoveEntryListModel()

        let searchModel = SearchModel(
            tagController: tagController,
            module: config.module,
            categoryTags: config.categoryTags
        )
        self.searchModel = searchModel
        let listDisplayModel = ListDisplayModel()
        self.listDisplayModel = listDisplayModel

        let itemController = ItemController(config: config)
        self.itemController = itemController
        let sheetController = SheetController(itemController: itemController)
        self.sheetController = sheetController
        let exportController = ExportController(itemController: itemController)
        self.exportController = exportController
        let gameController = GameController(
            itemController: itemController,
            exportController: exportController
        )
        self.gameController = gameController
        let linkController = LinkController(
            itemController: itemController,
            gameController: gameController
        )
        self.linkController = linkController
        let editController = EditController(
            itemController: itemController,
            tagController: tagController
        )
        self.editController = editController
        let importController = ImportController(
            itemController: itemController,
            editController: editController
        )
        self.importController = importController
        let searchController = SearchController(itemController: itemController)
        self.searchController = searchController
        viewController = ViewController()

        let folderListModel = FolderListModel(
            isSelectionMode: false,
            selection: [],
            navigationModel: navigationModel
        )
        let folderListController = FolderListController(
            listModel: folderListModel,
            listDisplayModel: listDisplayModel,
            itemControllable: itemController,
            searchRootControllable: SearchListController(
                searchController: searchController,
                searchModel: searchModel,
                listDisplayModel: listDisplayModel
            )
        )
        self.folderListController = folderListController

        let folderLinkModel = FolderListModel(
            isSelectionMode: false,
            selection: [],
            navigationModel: navigationModel
        )
        let linkDisplayModel = listDisplayModel.newListDisplayModel
        let folderLinkController = FolderListController(
            listModel: folderLinkModel,
            listDisplayModel: linkDisplayModel,
            itemControllable: itemController,
            searchRootControllable: SearchLinkController(
                searchController: searchController,
                searchModel: searchModel.newSearchModel,
                listDisplayModel: linkDisplayModel
            )
        )
        self.folderLinkController = folderLinkController

        editorLinkModel = EditorLinkModel(
            folderListController: folderLinkController,
            adventureSelectionModel: ItemSelectionModel(selection: [], isSingleSelection: false, allowCollections: true, allowEntrySelection: true),
            mapSelectionModel: ItemSelectionModel(selection: [], isSingleSelection: false, allowCollections: true, allowEntrySelection: true),
            pdfSelectionModel: ItemSelectionModel(selection: [], isSingleSelection: false, allowCollections: true, allowEntrySelection: true),
            ruleSelectionModel: ItemSelectionModel(selection: [], isSingleSelection: false, allowCollections: true, allowEntrySelection: true),
            tableSelectionModel: ItemSelectionModel(selection: [], isSingleSelection: false, allowCollections: true, allowEntrySelection: true),
            firstRow: [.rule, .adventure, .value, .dice, .table, .pdf],
            secondRow: [.map, .photo, .audio, .space, .weather],
            selection: .rule
        )
        // The inspector offers only what a step can be filled from.
        inspectorLinkModel = EditorLinkModel(
            folderListController: folderLinkController,
            ruleSelectionModel: ItemSelectionModel(selection: [], isSingleSelection: false, allowCollections: true, allowEntrySelection: true, onlyWithEntries: true),
            tableSelectionModel: ItemSelectionModel(selection: [], isSingleSelection: false, allowCollections: true, allowEntrySelection: true, onlyWithEntries: true),
            firstRow: [.rule, .table],
            selection: .rule
        )
        openFileWindowModel = OpenFileWindowModel(
            windowId: NetworkModules.rule.viewerWindowId,
            canShow: true
        ) { RuleViewerRoute.viewer($0) }

        rootController = ItemRootController(
            rootManager: nil,
            config: config,
            navigationModel: navigationModel,
            inspectorEditorLinkModel: inspectorLinkModel,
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
            viewControllable: viewController
        )
#if !os(tvOS)
        if let characterRoot {
            let provider = RuleCharacterRuleProvider(root: self)
            characterRuleProvider = provider
            characterRoot.ruleProvider = provider
        }
#endif
    }

    public func setUp(
        context: NSManagedObjectContext?,
        rootManager: RootManager,
        adventureRootControllable: any RootExportControllable,
        linkRegisterController: LinkRegisterController
    ) {
        rootController.rootManager = rootManager
        itemController.itemDataModel.dataController = context.map {
            DataController(
                context: $0,
                token: config.module.token
            )
        }
        itemController.itemDataModel.linkRegisterController = linkRegisterController
        exportController.hubControllable = adventureRootControllable
        exportController.setUp(rootManager: rootManager)
        linkController.setUp(rootManager: rootManager)
        editorLinkModel.rootManager = rootManager
        inspectorLinkModel.rootManager = rootManager
        editController.editorModel.sheetRootModel = SheetRootModel(
            rootManager: rootManager,
            linkControllable: linkController,
            sheetControllable: sheetController,
            itemId: UUID(),
            isEditor: true,
            editorModel: editController.editorModel.sheetEditorModel
        )

        syncTask?.cancel()
        syncTask = nil
        stepLinesTask?.cancel()
        syncDataController = nil
        if let dataControllable = itemController.itemDataModel.dataController, let context {
            let controller = EntitySyncDataController(
                context: context,
                dataControllable: dataControllable,
                itemController: itemController,
                entity: RPGRule.entity()
            )
            syncDataController = controller
            let loading = controller.start()
            syncTask = loading
            stepLinesTask = Task { [weak self] in
                await loading.value
                guard !Task.isCancelled else { return }
                await self?.readStoredStepLines()
            }
        }
    }

    /// Reads the ⚙ lines of every stored Rule into typed steps, once: the lines are gone afterwards. A Rule of an older
    /// version, package or device.
    func readStoredStepLines() async {
        guard let dataController = itemController.itemDataModel.dataController as? DataController else { return }
        do {
            try await dataController.flushPendingOperations()
            let ids = try await dataController.idsWithStepLines()
            for id in ids {
                if itemController.itemSync(for: id, noGame: true) == nil {
                    _ = await itemController.item(for: id)
                }
                readStepLines(of: id)
            }
        } catch {
            // Still unread: the next launch tries again, and a Rule is read when it is used.
            Logger(subsystem: "RuleRPG", category: "StepLines")
                .error("reading the step lines failed: \(error.localizedDescription, privacy: .private)")
        }
    }

    /// Reads the ⚙ lines of one Rule into typed steps, when it has some. Saved in the library also during a game.
    func readStepLines(of ruleId: UUID) {
        guard let rule = itemController.itemSync(for: ruleId, noGame: true),
              let entries = RuleStepMigration.migrated(rule.entries) else { return }
        let updated = rule.copy()
        updated.entries = entries
        itemController.replaceImportedModel(model: updated, isInsert: false, forceSave: true)
    }

    @ObservationIgnored let pdfRoot: PdfRootModel?
    @ObservationIgnored let tableRoot: TableRootModel?
    @ObservationIgnored let characterRoot: CharacterRootModel?
    @ObservationIgnored let photoRoot: PhotoRootModel?
#if !os(tvOS)
    /// What the Character generator gets its Rules from.
    @ObservationIgnored private var characterRuleProvider: RuleCharacterRuleProvider?
    /// The run of "New Rule from PDF"; `nil` without the modules it saves to.
    @ObservationIgnored lazy var pdfImport: RulePdfImportModel? = pdfImportSteps.map { RulePdfImportModel(steps: $0) }
#endif

    public let config: ModuleConfiguration
    public var navigationModel: ModuleNavigationModel
    @ObservationIgnored public var itemSelectionModel: ItemSelectionModel
    @ObservationIgnored public var linkSelectionModel: ItemSelectionModel
    public let removeEntryListModel: RemoveEntryListModel
    /// The step last tapped in the step list of a Rule; the review of an import marks its place on the page.
    var selectedStep: ItemRowModel?

    let searchModel: SearchModel
    let listDisplayModel: ListDisplayModel
    let itemController: ItemController
    let sheetController: SheetController
    @ObservationIgnored var exportController: ExportController
    @ObservationIgnored let gameController: GameController
    @ObservationIgnored let importController: ImportController
    @ObservationIgnored let linkController: LinkController
    @ObservationIgnored let searchController: SearchController
    @ObservationIgnored let editController: EditController
    @ObservationIgnored public let viewController: ViewController
    @ObservationIgnored let folderListController: FolderListController
    @ObservationIgnored let folderLinkController: FolderListController
    @ObservationIgnored var syncDataController: EntitySyncDataController?
    @ObservationIgnored var syncTask: Task<Void, Never>?
    @ObservationIgnored var stepLinesTask: Task<Void, Never>?
    @ObservationIgnored let editorLinkModel: EditorLinkModel
    @ObservationIgnored let inspectorLinkModel: EditorLinkModel
    @ObservationIgnored public let openFileWindowModel: OpenFileWindowModel
    @ObservationIgnored public let rootController: ItemRootController
}

extension RuleRootModel: ItemRootControllable {
    public var currentSelectedItemId: UUID? { folderListController.listModel.selectedItemId }
    public var rootManager: RootManager? { rootController.rootManager }
    public var configurable: any ModuleConfigurable { config }
    public var cacheControllable: (any ImageCacheControllable)? { nil }
    public var editControllable: any EditControllable { editController }
    public var exportControllable: any ExportControllable { exportController }
    public var gameControllable: any GameControllable { gameController }
    public var importControllable: any ImportControllable { importController }
    public var itemControllable: any ItemControllable { itemController }
    public var linkControllable: any LinkControllable { linkController }
    public var folderListControllable: any FolderListControllable { folderListController }
    public var folderLinkControllable: any FolderListControllable { folderLinkController }
    public var inspectorEditorLinkModel: EditorLinkModel? { inspectorLinkModel }
    public var pickerEditorLinkModel: EditorLinkModel? { editorLinkModel }
    public var searchControllable: any SearchControllable { searchController }
    public var sheetControllable: any SheetControllable { sheetController }
    public var viewControllable: any ViewControllable { viewController }
}

extension RuleRootModel: RootExportControllable {}


// @copyright André Trettin

import AVFoundation
import CoreRPG
import CoreData
import SwiftUI

@MainActor @Observable public final class AudioRootModel {
    @MainActor init(tagController: TagController) {
        let config = ModuleConfiguration()
        self.config = config

        let navigationModel = ModuleNavigationModel()
        self.navigationModel = navigationModel
        self.itemSelectionModel = ItemSelectionModel()
        self.linkSelectionModel = config.linkSelectionModel
        self.removeEntryListModel = RemoveEntryListModel()

        let searchModel = SearchModel(tagController: tagController, module: config.module, categoryTags: config.categoryTags)
        self.searchModel = searchModel
        let listDisplayModel = ListDisplayModel()
        self.listDisplayModel = listDisplayModel
        
        let audioPlayerModel = AudioPlayerModel()
        self.audioPlayerModel = audioPlayerModel

        let itemController = ItemController(config: config)
        self.itemController = itemController
        let audioController = AudioController(itemController: itemController, model: audioPlayerModel)
        self.audioController = audioController
        self.itemSoundController = ItemSoundController { [itemController] itemId in
            await itemController.soundData(for: itemId)
        }
        let sheetController = SheetController(itemController: itemController)
        self.sheetController = sheetController
        let exportController = ExportController(itemController: itemController)
        self.exportController = exportController
        let gameController = GameController(itemController: itemController, audioController: audioController, exportController: exportController)
        self.gameController = gameController
        let linkController = LinkController(itemController: itemController)
        self.linkController = linkController
        let editController = EditController(itemController: itemController, tagController: tagController)
        self.editController = editController
        let importController = ImportController(itemController: itemController, editController: editController)
        self.importController = importController
        let searchController = SearchController(itemController: itemController)
        self.searchController = searchController
        self.viewController = ViewController()
        
        let folderListModel = FolderListModel(isSelectionMode: false, selection: [], navigationModel: navigationModel)
        let folderListController = FolderListController(listModel: folderListModel, listDisplayModel: listDisplayModel, itemControllable: itemController, searchRootControllable: SearchListController(searchController: searchController, searchModel: searchModel, listDisplayModel: listDisplayModel))
        self.folderListController = folderListController
        
        let folderLinkModel = FolderListModel(isSelectionMode: false, selection: [], navigationModel: navigationModel)
        let linkDisplayModel = listDisplayModel.newListDisplayModel
        let folderLinkController = FolderListController(listModel: folderLinkModel, listDisplayModel: linkDisplayModel, itemControllable: itemController, searchRootControllable: SearchLinkController(searchController: searchController, searchModel: searchModel.newSearchModel, listDisplayModel: linkDisplayModel))
        self.folderLinkController = folderLinkController

        self.editorLinkModel = EditorLinkModel(
            folderListController: folderLinkController,
            firstRow: [],
            selection: .none
        )
        self.openFileWindowModel = OpenFileWindowModel()
        
        self.rootController = ItemRootController(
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
            viewControllable: viewController
        )

        audioPlayerModel.remoteCommandRouter = { [weak self] command in
            self?.routeRemoteCommand(command) ?? false
        }
        audioPlayerModel.isGameRunning = { [weak self] in
            self?.runningGameActions() != nil
        }
    }

    @MainActor public func setUp(context: NSManagedObjectContext?, rootManager: RootManager, adventureRootControllable: any RootExportControllable, linkRegisterController: LinkRegisterController) {
        rootController.rootManager = rootManager
        
        itemController.itemDataModel.dataController = context.map { DataController(context: $0, token: config.module.token) }
        itemController.itemDataModel.linkRegisterController = linkRegisterController

        exportController.exportModel.hubControllable = adventureRootControllable
        editController.editorModel.sheetRootModel = SheetRootModel(
            rootManager: rootManager,
            linkControllable: linkController,
            sheetControllable: sheetController,
            itemId: UUID(),
            isEditor: true,
            editorModel: editController.editorModel.sheetEditorModel
        )
        editorLinkModel.rootManager = rootManager
        
        syncTask?.cancel()
        syncTask = nil
        syncDataController = nil
        if let dataControllable = itemController.itemDataModel.dataController, let context {
            let controller = EntitySyncDataController(context: context, dataControllable: dataControllable, itemController: itemController, entity: RPGAudio.entity())
            syncDataController = controller
            syncTask = controller.start()
        }
    }

    public let config: ModuleConfiguration

    /// The actions of the running game, `nil` while none runs. Remote commands and the playback
    /// intents ask it whether to go through the game. The app's game sets the shared
    /// `IntentGameContext`; a test replaces this to run a game of its own.
    @ObservationIgnored var runningGameActions: @MainActor () -> NetworkActions? = {
        IntentGameContext.networkActions()
    }
    /// Whether this device may control the game's audio; a test replaces it for one root instead
    /// of changing the shared `IntentGameContext` under suites that run beside it.
    @ObservationIgnored var canControlGameAudio: @MainActor () -> Bool = {
        IntentGameContext.canControlGameAudio()
    }
    @MainActor public var navigationModel: ModuleNavigationModel
    @ObservationIgnored public var itemSelectionModel: ItemSelectionModel
    @ObservationIgnored public var linkSelectionModel: ItemSelectionModel
    public let removeEntryListModel: RemoveEntryListModel

    let searchModel: SearchModel
    let listDisplayModel: ListDisplayModel
    
    public let audioPlayerModel: AudioPlayerModel

    @ObservationIgnored let audioController: AudioController
    /// Plays item sounds outside the playlist, such as a weather's ambient and lightning sounds.
    @ObservationIgnored let itemSoundController: ItemSoundController
    @ObservationIgnored let itemController: ItemController
    @ObservationIgnored let editController: EditController
    @ObservationIgnored let exportController: ExportController
    @ObservationIgnored let gameController: GameController
    @ObservationIgnored let importController: ImportController
    @ObservationIgnored let linkController: LinkController
    @ObservationIgnored let searchController: SearchController
    @ObservationIgnored let sheetController: SheetController
    @MainActor @ObservationIgnored public let rootController: ItemRootController
    @ObservationIgnored public let viewController: ViewController

    @ObservationIgnored let folderListController: FolderListController
    @ObservationIgnored let folderLinkController: FolderListController

    @ObservationIgnored var syncDataController: EntitySyncDataController?
    @ObservationIgnored var syncTask: Task<Void, Never>?

    @MainActor @ObservationIgnored let editorLinkModel: EditorLinkModel
    @MainActor @ObservationIgnored public let openFileWindowModel: OpenFileWindowModel
}

@MainActor extension AudioRootModel: ItemRootControllable {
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

extension AudioRootModel {
    public var exportControllable: any ExportControllable { exportController }
    public var importControllable: any ImportControllable { importController }
    public var gameControllable: any GameControllable { gameController }
    @MainActor public var itemControllable: any ItemControllable { itemController }
    public var searchControllable: any SearchControllable { searchController }
    public var audioGameControllable: any (GameControllable & AudioGameStorable) { gameController }
}

// MARK: - AudioPlayer

extension AudioRootModel {
    @MainActor
    public var audioCoordinatorPlayback: AudioListenerCoordinator? {
        audioController.prewarm()
        return audioController.model.coordinator
    }

    /// Registers what the game does when a media-services reset gives the audio engine a new
    /// coordinator (`nil` removes it). It must not capture a SwiftUI view.
    @MainActor public func setAudioCoordinatorChangeHandler(_ handler: (@MainActor (AudioListenerCoordinator) -> Void)?) {
        audioController.model.coordinatorDidChange = handler
    }

    /// Gives the audio session back to other apps when this device plays nothing: the game
    /// activated it for its audio and never let go. See CODE_AUDIT_Audio2 §5.10.
    @MainActor public func releaseAudioSession() {
        audioController.releaseAudioSession()
    }

}

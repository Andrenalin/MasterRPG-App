// @copyright André Trettin

import CoreRPG
#if !os(tvOS)
import GeneratorRPG
#endif
import SwiftUI

#Preview(traits: .mockData) {
    @Previewable @Environment(MapRootModel.self) var root
    DetailListView(
        root: root,
        model: root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items[0]),
        folderListController: root.folderListController
    )
}

struct DetailListView: View {
    let root: MapRootModel
    let model: MapModel
    let folderListController: any FolderListControllable

#if !os(tvOS)
    /// "Add Maps from Files" of this window.
    @State private var atlasImport: MapAtlasImportModel
#endif

    init(root: MapRootModel, model: MapModel, folderListController: any FolderListControllable) {
        self.root = root
        self.model = model
        self.folderListController = folderListController
#if !os(tvOS)
        _atlasImport = State(initialValue: MapAtlasImportModel(root: root))
#endif
    }

    var body: some View {
        DetailFolderListView(root: root, model: model, folderListController: folderListController)
            .toolbar {
                toolbarContent
            }
            .themedSurface()
            .moduleTint(root.configurable.module)
#if !os(tvOS)
            .overlay {
                MapPictureTerrainCardOverlay(root: root, model: model)
            }
            .modifier(MapPictureTerrainAlertModifier(model: root.pictureTerrainModel))
            .modifier(MapAtlasImportPresentation(model: atlasImport))
#endif
            .userActivity(UserActivity.bundleIdentifierType, isActive: true) { activity in
                UserActivity.addPayLoad(for: activity, title: model.name, module: root.config.module, itemId: model.id)
#if !os(tvOS)
                root.addSiriContext(to: activity, itemId: model.id)
#endif
            }
#if !os(tvOS)
            .task(id: model.id) {
                await root.donateSiriViewingIntent(for: model.id)
            }
            .onChange(of: model.photoId) {
                withAnimation { root.editController.editorModel.sheetRootModel?.updateFromRoot() }
            }
            .sheetAIAssistant(
                generatorRoot: root.generatorRoot,
                rootModel: root.editController.editorModel.sheetRootModel,
                module: root.configurable.module
            )
#endif
    }

    @ToolbarContentBuilder var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .secondaryActionAll) {
            if !model.specialCategory {
                ControlGroup {
                    MapEditorButton(model: model)
                    EditTileButton(model: model)
#if !os(tvOS)
                    MapExtractToolBarButton(model: model)
#endif
                }
#if !os(tvOS)
                MapPictureTerrainButton(root: root, model: model)
                MapAtlasImportButton(model: atlasImport, map: model)
#endif
            }
        }
#if os(iOS)
        // Disabled, not removed, while the AI composer is open: an emptied keyboard toolbar makes
        // UIKit swap the input accessory view during the focus-change keyboard animation, which
        // crashes on iPad (NSLayoutConstraint in -[UIInputWindowControllerHostingItem
        // inputAssistantHostView]).
        ToolbarItemGroup(placement: .keyboard) {
            ForEach(root.editorLinkModel.modulesRow, id: \.self) { module in
                AddLinkButton(root: root, model: model, module: module)
                    .disabled(root.editController.editorModel.sheetRootModel?.isAIModeActive == true)
            }
        }
#endif
    }
}

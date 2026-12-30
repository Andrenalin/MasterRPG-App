// @copyright André Trettin

import CoreRPG
import SwiftUI

#Preview(traits: .mockData) {
    @Previewable @Environment(PhotoRootModel.self) var root
    DetailListView(
        root: root,
        model: root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items[0]),
        folderListController: root.folderListController
    )
}

struct DetailListView: View {
    let root: PhotoRootModel
    let model: PhotoModel
    let folderListController: any FolderListControllable

    var body: some View {
        let _ = Self.printViewChangesOnlyInDebug()
        DetailFolderListView(root: root, model: model, folderListController: folderListController)
            .toolbar {
                ToolbarItemGroup(placement: .secondaryActionAll) {
                    if model.url != nil && !model.specialCategory {
                        ControlGroup {
                            ConvertImageEditor(model: model)
                        }
#if !os(tvOS)
                        // A video has no picture to analyze.
                        if #available(anyAppleOS 27.0, *), model.fileUrl?.mediaKind != .video {
                            ExtractInformationToolBarButton(route: PhotoDetailRoute.photoExtraction(model.id), isDisabled: false)
                        }
#endif
                    }
                }
            }
            .moduleTint(root.configurable.module)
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
#endif
    }
}

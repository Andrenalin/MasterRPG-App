// @copyright André Trettin

import CoreRPG
import DiceRPG
#if !os(tvOS)
import GeneratorRPG
#endif
import SwiftUI

public struct ViewController: Sendable {
    public let thumbnailRowViewType: ThumbnailRowViewType = .custom
}

extension ViewController: ViewControllable {
    @MainActor public func thumbnailRowView(for itemId: UUID) -> AnyView {
        AnyView(ThumbnailPhotoRow(itemId: itemId).equatable())
    }

    @MainActor public func thumbnailRowView(for model: any ItemDataAccessible) -> AnyView {
        AnyView(ThumbnailPhotoRow(itemId: model.id, item: model as? AdventureModel).equatable())
    }
}

// MARK: - Batch Extraction

#if !os(tvOS)
extension ViewController {
    public var supportsBatchExtraction: Bool { true }

    @MainActor public func batchExtractionView(itemController: any ItemControllable, editController: any EditControllable, ids: [UUID]) -> AnyView? {
        guard itemController is ItemController else { return nil }
        return AnyView(
            BatchTextSummaryExtractionView(
                module: .adventure,
                ids: ids,
                itemController: itemController,
                editController: editController
            )
        )
    }
}
#endif

// MARK: - Viewer

public extension ViewController {
    @MainActor func dropChooseView(model: ItemSelectionModel) -> some View {
        DropChooseView(selectionModel: model)
            .environment(model)
    }
    
    @MainActor func linkListView(type: LinkRootType, itemSelectionModel: ItemSelectionModel) -> some View {
        LinkRootView(type: type, itemSelectionModel: itemSelectionModel)
    }
    
    @MainActor func viewer(
        root: AdventureRootModel,
        itemId: UUID,
        configuration: ViewerConfiguration,
        dismissAction: (() -> Void)? = nil
    ) -> some View {
        let model = root.itemController.itemOrEmpty(for: itemId)
        return AdventureSheet(
            model: model,
            configuration: configuration,
            dismissAction: dismissAction
        )
    }
    
    /// The editor of an Adventure as the detail of the library shows it (`DetailListView` without its toolbar), to be a part
    /// of another screen such as the review of an import.
    @MainActor func detailEditorView(root: AdventureRootModel, itemId: UUID) -> some View {
        DetailFolderListView(root: root, model: root.itemController.itemOrEmpty(for: itemId), folderListController: root.folderListController)
            .moduleTint(root.configurable.module)
    }

    /// The content of an adventure viewer window; the game view while a game shows the adventure.
    @MainActor func windowViewer(root: AdventureRootModel, selection: WindowItemSelection, closeButton: Bool) -> some View {
        AdventureWindowViewer(root: root, itemId: selection.itemId, closeButton: closeButton)
    }

    @MainActor func gameView(
        root: AdventureRootModel,
        focusedIds: [UUID]
    ) -> some View {
        Group {
            if let select = focusedIds.first {
                viewer(
                    root: root,
                    itemId: select,
                    configuration: ViewerConfiguration(
                        closeButton: false,
                        addToolbar: true,
                        isGame: true
                    )
                )
            } else {
                LinkRootView(type: .inspector, itemSelectionModel: ItemSelectionModel())
            }
        }
    }
    
    @MainActor func gameModuleListView(root: AdventureRootModel, isPlayer: Bool) -> some View {
        EditorLinkView(root: root.rootController, model: AdventureModel.empty, editorLinkModel: isPlayer ? root.playerLinkModel : root.editorLinkModel)
    }
}

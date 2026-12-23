// @copyright André Trettin

import CharacterRPG
import CoreRPG
import PdfRPG
import PhotoRPG
import SwiftUI
import TableRPG

public enum RuleFactory {
    @MainActor
    public static func root(
        tagController: TagController, pdfRoot: PdfRootModel? = nil, tableRoot: TableRootModel? = nil,
        characterRoot: CharacterRootModel? = nil, photoRoot: PhotoRootModel? = nil
    ) -> RuleRootModel {
        RuleRootModel(
            tagController: tagController, pdfRoot: pdfRoot, tableRoot: tableRoot, characterRoot: characterRoot, photoRoot: photoRoot
        )
    }

    @MainActor
    public static func rootView() -> some View {
        RuleRootView()
    }

    @MainActor @ViewBuilder
    public static func detailView(root: RuleRootModel) -> some View {
        if let itemId = root.navigationModel.selectedItemId {
            ItemSplitDetailRouteRootView(
                root: root.rootController,
                route: RuleRoute.detail(itemId)
            )
        } else {
            SplitContentUnavailableView(module: .rule)
        }
    }
}


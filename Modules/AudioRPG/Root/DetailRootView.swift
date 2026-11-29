// @copyright André Trettin

import CoreRPG
import SwiftUI

struct DetailRootView: View {
    let root: AudioRootModel
    let model: AudioModel

    @Environment(\.networkActions) private var networkActions
    @Environment(AppGameStateModel.self) private var appGameStateModel: AppGameStateModel?

    var body: some View {
        DetailListView(root: root, model: model, folderListController: root.folderListController)
            .detailInspectorModifier(root: root.rootController)
#if os(iOS) || os(visionOS)
            .siriTip(for: PlayAudioIntent(), storageKey: "suggest.playAudioShortcut")
#endif
            // `initial`: a row's context menu selects the row and sets the flag in one step, so
            // the new row's detail appears with it already set. See CODE_AUDIT_30 §5.5.
            .onChange(of: root.navigationModel.triggerSpaceAction, initial: true) {
                guard root.navigationModel.triggerSpaceAction else { return }
                root.navigationModel.triggerSpaceAction = false
                // The same entry point as the play buttons: a folder plays its playlist.
                root.toggleItem(id: model.id, isGameRunning: appGameStateModel?.isGameRunning == true, networkActions: networkActions)
            }
    }
}

#Preview(traits: .mockData) {
    @Previewable @Environment(AudioRootModel.self) var root
    ManagedNavigationStack {
        DetailRootView(root: root, model: root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items.first ?? AudioModel.previewId))
            .preferredColorScheme(.dark)
    }
}

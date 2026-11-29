// @copyright André Trettin

import CoreRPG
import PhotoRPG
import SwiftUI

struct PhotoDropSection: View {
    let root: AdventureRootModel
    let model: AdventureModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// This editor's own selection, not one shared on the root that two open editors overwrite.
    /// See CODE_AUDIT_30 §5.33.
    @State private var selectionPhoto = ItemSelectionModel()

    var body: some View {
        root.photoRoot.viewController.dropSelectionView(model: selectionPhoto)
            .onChange(of: selectionPhoto.itemId) {
                withAnimation(reduceMotion ? nil : .easeInOut) {
                    // The editor persists also during a game.
                    root.editController.add(photoId: selectionPhoto.itemId, itemId: model.id, forceSave: true)
                }
            }
            .task(id: model.photoId) {
                selectionPhoto.resetSelection(itemId: model.photoId, entryId: nil)
            }
    }
}

#Preview(traits: .mockData) {
    PhotoDropSection(root: .preview, model: .preview)
}

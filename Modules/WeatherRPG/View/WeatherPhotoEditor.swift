// @copyright André Trettin

import CoreRPG
import SwiftUI

#Preview(traits: .mockData) {
    @Previewable @Environment(WeatherRootModel.self) var root
    WeatherPhotoEditor(model: root.itemController.itemOrEmpty(for: root.itemController.itemDataModel.items[0]))
}

struct WeatherPhotoEditor: View {
    let model: WeatherModel

    @Environment(WeatherRootModel.self) private var root
    /// This editor's own selection: one shared on the root let two open editors (two windows,
    /// an editor and its window) write each other's photo into their weather.
    /// See CODE_AUDIT_30 §5.33.
    @State private var selectionPhoto = ItemSelectionModel()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Section {
            root.viewController.photoSelection(root: root, selectionModel: selectionPhoto)
                // Both follow Reduce Motion. See CODE_AUDIT_30 §8.1.
                .onChange(of: selectionPhoto.selection) {
                    withAnimation(Animation.easeInOut.reduced(if: reduceMotion)) { root.editController.add(photoId: selectionPhoto.itemId, itemId: model.id, forceSave: true) }
                }
                .onChange(of: model.photoId, initial: true) {
                    withAnimation(Animation.easeInOut.reduced(if: reduceMotion)) { selectionPhoto.resetSelection(itemId: model.photoId, entryId: nil) }
                }
        } header: {
            WeatherSectionHeader(titleKey: "Photo", bundle: .module)
        }
    }
}

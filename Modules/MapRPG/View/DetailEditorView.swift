// @copyright André Trettin

import CoreRPG
import PhotoRPG
import SwiftUI

struct DetailEditorView: View {
    let root: MapRootModel
    let model: MapModel

    var body: some View {
        DetailSelectionEditorView(root: root, model: model)
            .onChange(of: model.id, initial: true) {
                root.editController.editorModel.sheetRootModel?.reset(itemId: model.id)
            }

        DetailEntriesView(root: root, model: model)
    }
}

#Preview(traits: .mockData) {
    let root = MapRootModel.previewFixture()
    DetailEditorView(
        root: root,
        model: root.itemController.itemOrEmpty(for: MapModel.previewId)
    )
    .environment(root)
}

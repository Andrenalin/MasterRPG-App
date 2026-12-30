// @copyright André Trettin

import CoreRPG
import SwiftUI

struct EditTileButton: View {
    let model: MapModel

    @Environment(\.navigator) private var navigator
    @Environment(ScenesManager.self) private var scenesManager
    @Environment(MapRootModel.self) private var root

    var body: some View {
        Button {
            MapEditorKind.tile.open(model: model, root: root, navigator: navigator, scenesManager: scenesManager)
        } label: {
            Label {
                Text("Edit Tile", bundle: .module)
            } icon: {
                Image(systemName: "skew")
            }
        }
        .disabled(!MapEditorKind.tile.isAvailable(for: model))
    }
}

#Preview(traits: .mockData) {
    EditTileButton(model: .preview)
}

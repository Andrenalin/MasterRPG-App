// @copyright André Trettin

import CoreRPG
import SwiftUI
import TipKit

struct MapEditorButton: View {
    let model: MapModel

    @Environment(\.navigator) private var navigator
    @Environment(ScenesManager.self) private var scenesManager
    @Environment(MapRootModel.self) private var root

    var body: some View {
        Button {
            MapEditorKind.map.open(model: model, root: root, navigator: navigator, scenesManager: scenesManager)
            MasterRPGTips.recordMapEditorOpened()
        } label: {
            Label {
                Text("Map Editor", bundle: .module)
            } icon: {
                Image(systemName: "mappin.and.ellipse")
            }
        }
        .popoverTip(MasterRPGTips.openMapEditor)
        .disabled(!MapEditorKind.map.isAvailable(for: model))
    }
}

#Preview(traits: .mockData) {
    MapEditorButton(model: .preview)
}

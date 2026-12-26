// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import SwiftUI

/// "Create 3D Landscape" for a map with a picture, or "Remove 3D Landscape" once it has one.
struct MapPictureTerrainButton: View {
    let root: MapRootModel
    let model: MapModel

    var body: some View {
        switch MapPictureTerrainModel.offer(for: model) {
        case .create:
            if root.pictureTerrainModel.workingMapIds.contains(model.id) {
                ProgressView()
                    .accessibilityLabel(Text("Creating 3D Landscape", bundle: .module))
            } else {
                Button {
                    Task { await root.pictureTerrainModel.create(for: model.id, root: root) }
                } label: {
                    Label {
                        Text("Create 3D Landscape", bundle: .module)
                    } icon: {
                        Image(systemName: "mountain.2")
                    }
                }
            }
        case .remove:
            Button {
                root.pictureTerrainModel.remove(for: model.id, root: root)
            } label: {
                Label {
                    Text("Remove 3D Landscape", bundle: .module)
                } icon: {
                    Image(systemName: "square.3.layers.3d.slash")
                }
            }
        case nil:
            EmptyView()
        }
    }
}

/// Tells that the picture of a map could not be read.
struct MapPictureTerrainAlertModifier: ViewModifier {
    @Bindable var model: MapPictureTerrainModel

    func body(content: Content) -> some View {
        content.alert(Text("The 3D landscape could not be created", bundle: .module), isPresented: $model.isFailed) {
            Button {} label: {
                Text("OK", bundle: .module)
            }
        } message: {
            Text("The picture of this map could not be read. A video has no 3D landscape.", bundle: .module)
        }
    }
}

#Preview(traits: .mockData) {
    MapPictureTerrainButton(root: MapRootModel.previewFixture(), model: .preview)
}

#endif

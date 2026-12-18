// @copyright André Trettin

import CoreRPG
import SwiftUI

public extension SpaceRootModel {
    /// Whether the 3D Object `itemId` exists here with a model file, so a scene can be shown for it. A map that
    /// points to an object a player does not have (yet) shows no way to the scene.
    @MainActor
    func hasScene(itemId: UUID?) -> Bool {
        guard let itemId else { return false }
        return itemController.itemSync(for: itemId)?.fileUrl != nil
    }
}

#if !os(tvOS)
/// The model of a 3D Object as a scene to look around in (orbit and zoom; a window or the immersive space on
/// visionOS). Other modules show it where the item is part of their own content, such as the scanned building of a map.
public struct SpaceSceneView: View {
    public init(root: SpaceRootModel, itemId: UUID) {
        self.root = root
        self.itemId = itemId
    }

    let root: SpaceRootModel
    let itemId: UUID

    @State private var loadAttempt = 0

    public var body: some View {
        SpaceViewer(root: root, id: itemId, isModal: false, retry: { loadAttempt += 1 })
            .id(SpaceViewerLoadKey(id: itemId, version: root.itemController.itemOrEmpty(for: itemId).version, attempt: loadAttempt))
            .environment(root)
            .environment(CacheItemListModel())
    }
}
#endif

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

#if !os(tvOS)
import RealityKit

/// Why a 3D Object could not be loaded as a scene.
public enum SpaceSceneLoadError: Error, Equatable {
    /// The item has no model file on this device.
    case fileMissing
    /// The file is far larger than the app accepts as a source file, and RealityKit parses it on the main actor.
    case tooLarge
    /// The model has no geometry to show.
    case empty
}

public extension SpaceRootModel {
    /// The model of the 3D Object `itemId` as an entity, for a module that shows it as part of its own scene (the scanned
    /// building on the 3D game table). The same rules as the viewer's: an iCloud placeholder is downloaded first, an
    /// oversized file and a model without geometry are refused.
    @MainActor
    func loadSceneEntity(itemId: UUID) async throws -> Entity {
        if let fileUrl = await itemController.item(for: itemId)?.fileUrl {
            do {
                try await itemController.fileUrlDataController?.download(fileUrl: fileUrl)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // A file that is already local still loads.
            }
            try Task.checkCancellation()
        }
        guard let url = await itemController.loadableUrl(itemId: itemId) else { throw SpaceSceneLoadError.fileMissing }

        let securityScope = url.startSecurityScopedAccess()
        defer { securityScope.stop() }

        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > ByteLimits.maximumSourceFileBytes {
            throw SpaceSceneLoadError.tooLarge
        }
        let entity = try await Entity(contentsOf: url, withName: "3DMaster")
        guard !entity.visualBounds(relativeTo: nil).isEmpty else { throw SpaceSceneLoadError.empty }
        return entity
    }
}
#endif

public extension SpaceRootModel {
    /// The version of the model file of the 3D Object `itemId` here, `nil` when it has none. A scene entity is rebuilt when it
    /// changes.
    @MainActor
    func sceneVersion(itemId: UUID) -> Int? {
        guard let item = itemController.itemSync(for: itemId), item.fileUrl != nil else { return nil }
        return item.version
    }
}

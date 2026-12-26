// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreRPG
import Foundation
import Observation
import PhotoRPG

/// "Create 3D Landscape": reads the relief, woods and houses out of the picture of a map, for the 3D table, and takes them
/// away again. The map keeps its picture, rooms and pins, and both can be undone.
@MainActor @Observable
final class MapPictureTerrainModel {
    enum Offer: Equatable {
        case create
        case remove
    }

    /// The maps whose picture is being read.
    private(set) var workingMapIds: Set<UUID> = []
    /// Set when a picture could not be read.
    var isFailed = false

    /// What a map offers: nothing without a picture, and nothing for a generated map, which has a terrain of its own.
    static func offer(for map: MapModel) -> Offer? {
        guard map.photoId != nil, map.category != .landscape else { return nil }
        guard let terrain = map.terrain else { return .create }
        guard terrain.isFromPicture == true else { return nil }
        return terrain == .removedFromPicture ? .create : .remove
    }

    func create(for mapId: UUID, root: MapRootModel) async {
        guard !workingMapIds.contains(mapId),
              let map = root.itemController.itemSync(for: mapId), Self.offer(for: map) == .create,
              let photoId = map.photoId else { return }
        workingMapIds.insert(mapId)
        defer { workingMapIds.remove(mapId) }

        var degrees = map.degrees
        if !map.hasRecordedDegrees,
           let geometry = await root.photoRoot.fetchPhotoGeometry(for: photoId, useGame: false) {
            degrees = geometry.degrees
        }
        guard let image = await root.photoRoot.fetchPhotoAnalysisImage(for: photoId),
              let terrain = await MapPictureTerrainAnalyzer.terrain(of: image, degrees: degrees) else {
            isFailed = true
            return
        }
        // Written onto the map as it is now: it may have changed, or be gone, while the picture was read.
        guard let target = root.editController.editModel(for: mapId), target.photoId == photoId else { return }
        target.terrain = terrain
        root.editController.save(
            updated: target, message: String(localized: "Create 3D Landscape", bundle: .module), forceSave: true
        )
    }

    func remove(for mapId: UUID, root: MapRootModel) {
        guard let target = root.editController.editModel(for: mapId), Self.offer(for: target) == .remove else { return }
        target.terrain = .removedFromPicture
        root.editController.save(
            updated: target, message: String(localized: "Remove 3D Landscape", bundle: .module), forceSave: true
        )
    }
}

#endif

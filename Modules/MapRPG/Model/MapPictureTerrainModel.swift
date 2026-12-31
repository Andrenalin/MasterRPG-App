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

    /// What a map's card says.
    enum Card: Equatable {
        case creating
        case created
        case removed

        var announcement: String {
            switch self {
            case .creating: String(localized: "Creating 3D Landscape", bundle: .module)
            case .created: String(localized: "3D Landscape Created", bundle: .module)
            case .removed: String(localized: "3D Landscape Removed", bundle: .module)
            }
        }
    }

    /// The maps whose picture is being read.
    private(set) var workingMapIds: Set<UUID> = []
    /// The maps whose landscape was just made or taken away, until their card is closed.
    private var finishedCards: [UUID: Card] = [:]
    /// Set when a picture could not be read.
    var isFailed = false

    /// What a map offers: nothing without a picture, and nothing for a generated map, which has a terrain of its own.
    static func offer(for map: MapModel) -> Offer? {
        guard map.photoId != nil, map.category != .landscape else { return nil }
        guard let terrain = map.terrain else { return .create }
        guard terrain.isFromPicture == true else { return nil }
        return terrain == .removedFromPicture ? .create : .remove
    }

    /// The card `map` shows, if any. A result that no longer holds, such as after an undo, is not said again.
    func card(for map: MapModel) -> Card? {
        if workingMapIds.contains(map.id) { return .creating }
        return switch finishedCards[map.id] {
        case .created where Self.offer(for: map) == .remove: .created
        case .removed where Self.offer(for: map) == .create: .removed
        default: nil
        }
    }

    func dismissCard(for mapId: UUID) {
        finishedCards[mapId] = nil
    }

    func create(for mapId: UUID, root: MapRootModel) async {
        guard !workingMapIds.contains(mapId),
              let map = root.itemController.itemSync(for: mapId), Self.offer(for: map) == .create,
              let photoId = map.photoId else { return }
        workingMapIds.insert(mapId)
        finishedCards[mapId] = nil
        defer { workingMapIds.remove(mapId) }

        let degrees = await root.shownDegrees(of: map, photoId: photoId)
        guard let image = await root.photoRoot.fetchPhotoAnalysisImage(for: photoId),
              let terrain = await MapPictureTerrainAnalyzer.terrain(of: image, degrees: degrees) else {
            isFailed = true
            return
        }
        // Written onto the map as it is now: it may have changed, or be gone, while the picture was read.
        guard let target = root.editController.editModel(for: mapId), target.photoId == photoId else { return }
        target.terrain = terrain
        save(target, root: root, message: String(localized: "Create 3D Landscape", bundle: .module))
        finishedCards[mapId] = .created
    }

    func remove(for mapId: UUID, root: MapRootModel) {
        guard let target = root.editController.editModel(for: mapId), Self.offer(for: target) == .remove else { return }
        target.terrain = .removedFromPicture
        save(target, root: root, message: String(localized: "Remove 3D Landscape", bundle: .module))
        finishedCards[mapId] = .removed
    }

    /// Keeps the terrain of `map`, which may be the copy of a running game, in the library too. The forced save of a game
    /// takes none of a map's own fields over, and wrote nothing at all for a map the game has not loaded.
    private func save(_ map: MapModel, root: MapRootModel, message: String) {
        guard root.itemController.itemDataModel.isGameMode,
              let library = root.itemController.itemSync(for: map.id, noGame: true)?.copy() as? MapModel else {
            root.editController.save(updated: map, message: message, forceSave: true)
            return
        }
        library.terrain = map.terrain
        root.editController.saveForced(library: library, game: map, message: message)
    }
}

#endif

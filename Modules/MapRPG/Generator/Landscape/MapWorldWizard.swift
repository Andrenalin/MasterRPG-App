// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Observation
import SwiftUI

/// "New World from Generator…": the landscape wizard at the scale of a world. The new map is filed in a Map folder of its
/// own, and the module that asked for the world writes what goes with it.
@MainActor @Observable
public final class MapWorldWizard {
    /// - Returns: the Adventure that tells about the new world, and how the map belongs to it; `nil` when it could not be
    ///   written. The map stays either way.
    public typealias Saved = @MainActor (_ mapId: UUID, _ mapFolderId: UUID?) async -> MapWorldMembership?

    @ObservationIgnored private weak var root: MapRootModel?
    @ObservationIgnored private let saved: Saved
    /// The Adventure of each world map made, by the map's id.
    @ObservationIgnored private var adventures: [UUID: UUID] = [:]

    public init(root: MapRootModel, saved: @escaping Saved) {
        self.root = root
        self.saved = saved
    }

    @ObservationIgnored private(set) lazy var landscape = MapLandscapeModel { [weak self] made in
        await self?.save(made)
    }

    public func begin() {
        landscape.beginWorld()
    }

    private func save(_ made: MapLandscapeSave) async -> UUID? {
        guard let root,
              let mapId = await root.saveLandscapeMap(
                  made.landscape, name: made.name, description: made.description, places: made.places,
                  languageCode: made.languageCode
              ) else { return nil }
        let photoIds = [root.itemController.itemSync(for: mapId, noGame: true)?.photoId].compactMap { $0 }
        let folderId = await root.fileGeneratedMaps([mapId], photoIds: photoIds, folderName: made.name)
        if let membership = await saved(mapId, folderId) {
            await root.setWorldMembership(membership, ofMap: mapId)
            adventures[mapId] = membership.adventureId
        }
        return mapId
    }

    /// The Adventure to open for the new map.
    fileprivate func adventureId(of mapId: UUID) -> UUID? {
        adventures[mapId]
    }
}

public extension View {
    /// Presents the questions of `wizard`.
    /// - Parameter open: opens the Adventure of the new world.
    func mapWorldWizard(_ wizard: MapWorldWizard, open: @escaping @MainActor (_ adventureId: UUID) -> Void) -> some View {
        modifier(MapLandscapePresentationModifier(model: wizard.landscape) { mapId in
            if let adventureId = wizard.adventureId(of: mapId) { open(adventureId) }
        })
    }
}

#endif

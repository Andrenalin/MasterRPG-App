// @copyright André Trettin

import CoreRPG
import Foundation
import SpaceRPG

/// The scanned building of a map (`MapModel.sceneObjectId`) as the game and the 3D table use it.
public extension MapRootModel {
    /// The 3D Object of the scanned building of the game map `itemId`, `nil` for a map without one.
    @MainActor
    func sceneObjectId(for itemId: UUID) -> UUID? {
        gameController.gameItem(for: itemId).sceneObjectId
    }

    /// Whether the game map `itemId` has a scanned building whose model file is on this device.
    @MainActor
    func hasScene(mapId itemId: UUID) -> Bool {
        spaceRoot?.hasScene(itemId: sceneObjectId(for: itemId)) == true
    }

    /// Whether the game master shows the scanned building of the game map `itemId` on the 3D table.
    @MainActor
    func isSceneOnTable(mapId itemId: UUID) -> Bool {
        gameController.gameItem(for: itemId).isSceneOnTable
    }

    /// Switches the scanned building of the game map `itemId` on or off for the 3D table. The caller sends the content
    /// update that carries it to the players. Returns `false` when the map has no scene to show.
    @discardableResult
    @MainActor
    func toggleSceneOnTable(itemId: UUID) -> Bool {
        let map = gameController.gameItem(for: itemId)
        guard map.sceneObjectId != nil else { return false }
        map.isSceneOnTable.toggle()
        return true
    }
}

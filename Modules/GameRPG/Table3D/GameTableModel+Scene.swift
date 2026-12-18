// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import CoreRPG
import Foundation
import MapRPG
import RealityKit
import SpaceRPG
import SwiftUI
import os.log

/// The scanned building of a map (its 3D Object) standing on the table, over the map. The game master switches it on and
/// off (`MapModel.isSceneOnTable`), which reaches every player's table with the map content; a player's device asks for the
/// model file like for a pin photo (`PlayerController.requestMissingMapImages`) and shows it when it is here.
///
/// The model has no collision or input components, so pins, rooms and the board keep every gesture.
@MainActor
final class TableSceneLayer {
    /// The parent of the model, in the table's root space. Disabled while nothing shows.
    let entity: Entity

    /// What the loaded model is: the 3D Object and the version of its file.
    struct Loaded: Equatable {
        let objectId: UUID
        let version: Int
    }

    private(set) var loaded: Loaded?
    /// The model that failed to load last, not tried again until the 3D Object or its file changes.
    private(set) var failed: Loaded?
    private var model: Entity?
    private var bounds: (min: SIMD3<Float>, max: SIMD3<Float>)?
    private(set) var appliedFit: TableSceneFit?

    init() {
        entity = Entity()
        entity.name = "ScannedBuilding"
        entity.isEnabled = false
    }

    /// Replaces the model. Its own bounds are measured once, here, for every later `fit`.
    func install(_ newModel: Entity, as loaded: Loaded) {
        model?.removeFromParent()
        let box = newModel.visualBounds(relativeTo: nil)
        bounds = (box.min, box.max)
        model = newModel
        self.loaded = loaded
        failed = nil
        appliedFit = nil
        entity.addChild(newModel)
    }

    func markFailed(_ failure: Loaded) {
        failed = failure
    }

    /// The bounds of the loaded model in its own space.
    var modelBounds: (min: SIMD3<Float>, max: SIMD3<Float>)? { bounds }

    /// Puts the loaded model where `fit` says and shows it. A fit that did not change is not applied again, because this runs on
    /// every map sync.
    func apply(_ fit: TableSceneFit) {
        guard let model else { return }
        entity.isEnabled = true
        guard appliedFit != fit else { return }
        appliedFit = fit
        model.scale = SIMD3<Float>(repeating: fit.scale)
        model.orientation = simd_quatf(angle: fit.yaw, axis: SIMD3<Float>(0, 1, 0))
        model.position = fit.position
    }

    /// Hides the building but keeps the loaded model, so switching it on again is instant.
    func hide() {
        entity.isEnabled = false
    }

    /// Drops the model: another 3D Object, or none.
    func unload() {
        entity.isEnabled = false
        model?.removeFromParent()
        model = nil
        bounds = nil
        loaded = nil
        appliedFit = nil
    }
}

extension GameTableModel {
    /// Adds the scene's parent to the table's root, where the board, the pins and the rooms live.
    func attachScene() {
        renderer.root.addChild(sceneLayer.entity)
    }

    // MARK: - GameToolBarSession

    var hasScene: Bool {
        guard let mapId = currentMapId, !isPreview else { return false }
        return mapRoot.hasScene(mapId: mapId)
    }

    var isSceneOnTable: Bool {
        guard let mapId = currentMapId, !isPreview else { return false }
        return mapRoot.isSceneOnTable(mapId: mapId)
    }

    /// Switches the scanned building on or off for every table, as a content update like the other structural edits.
    func toggleSceneOnTable() {
        guard isGameMaster, !isPreview, let mapId = currentMapId,
              mapRoot.toggleSceneOnTable(itemId: mapId) else { return }
        Task { await refreshScene() }
        broadcastMapContentEdit(for: mapId)
    }

    // MARK: - Showing the scene

    /// Brings the table's building in line with the map: shown when the game master switched it on (always in the editor's
    /// preview, which is the game master's own view) and the model file is here, hidden otherwise. Idempotent; it runs
    /// after every map change and remote map update. The work belongs to the model, so a newer request replaces an older.
    func refreshScene() async {
        sceneTask?.cancel()
        let task = Task { await applyScene() }
        sceneTask = task
        await task.value
    }

    /// The 3D Object the table should show for `map`, `nil` for none.
    private func sceneObjectToShow(for map: MapModel) -> UUID? {
        guard let objectId = map.sceneObjectId else { return nil }
        return isPreview || map.isSceneOnTable ? objectId : nil
    }

    private func applyScene() async {
        guard let map = currentMapModel(),
              let objectId = sceneObjectToShow(for: map),
              let spaceRoot = mapRoot.spaceRoot,
              let version = spaceRoot.sceneVersion(itemId: objectId) else {
            // Switched off, no scene, or the file has not arrived (`PlayerController` shows it when it does). A model stays
            // loaded while its map has one, so switching it on again is instant.
            if currentMapModel()?.sceneObjectId == nil {
                sceneLayer.unload()
            } else {
                sceneLayer.hide()
            }
            return
        }

        let wanted = TableSceneLayer.Loaded(objectId: objectId, version: version)
        if sceneLayer.loaded != wanted {
            guard sceneLayer.failed != wanted else {
                sceneLayer.hide()
                return
            }
            // Not loaded yet: a different model stays out of sight while this one loads.
            sceneLayer.hide()
            do {
                let entity = try await spaceRoot.loadSceneEntity(itemId: objectId)
                guard !Task.isCancelled, currentMapId == map.id else { return }
                sceneLayer.install(entity, as: wanted)
            } catch is CancellationError {
                return
            } catch {
                sceneLayer.markFailed(wanted)
                Logger.gameTable.error("Could not load the scanned building: \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
                return
            }
        }

        guard let bounds = sceneLayer.modelBounds,
              let projection = MapTableProjection.make(mapModel: map, mapImage: currentMapImage, degrees: currentMapDegrees),
              let fit = TableSceneFit.make(
                  sceneMin: bounds.min,
                  sceneMax: bounds.max,
                  footprint: TableSceneFit.footprint(
                      of: map.entries.filter { !$0.isHexGrid }.map(\.coordinates),
                      canvas: projection.imageSize
                  ),
                  projection: projection,
                  floorY: MapTableProjection.pinHeight
              ) else {
            sceneLayer.hide()
            return
        }
        sceneLayer.apply(fit)
    }
}

#endif

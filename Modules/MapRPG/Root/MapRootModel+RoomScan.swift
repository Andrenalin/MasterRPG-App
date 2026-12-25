// @copyright André Trettin

import CoreRPG
import Foundation
import PhotoRPG

extension MapRootModel {
    /// Saves a scanned building as a new Map, also during a game. The map has the floor plan as its picture (a Photo, made
    /// here), the rooms of the scan as its rooms and the walls and doors as its walls. The 3D model of the scan is not
    /// kept: the 3D table builds the map's own 3D view. The map has no hex grid (the picture is a floor plan).
    /// Nothing stays behind when the picture cannot be written.
    /// - Returns: the id of the new map; `nil` when the picture could not be made or saved.
    @MainActor
    func saveScannedMap(_ outcome: RoomScanOutcome, name: String) async -> UUID? {
        defer {
            // The model of the scan lives in a folder of its own that nothing keeps.
            try? FileManager.default.removeItem(at: outcome.modelUrl.deletingLastPathComponent())
        }
        let layout = RoomScanLayout(plan: outcome.plan)
        let drawn: Data?
        if let texture = outcome.floorTexture {
            // The floors of the scan are textured the way a generated place is.
            let picture = MapGeneratorPicture(
                structure: .building, labels: [:], stairIds: [], waterIds: [], passageIds: [],
                floorTextures: Dictionary(uniqueKeysWithValues: layout.rooms.map { ($0.id, texture) }),
                showsGrid: false, storyLabels: [:], showsDoors: false
            )
            drawn = await MapGeneratorImageRenderer.encodedPng(of: layout, picture: picture)
        } else {
            drawn = RoomScanImageRenderer.pngData(of: layout)
        }
        guard let picture = drawn,
              let photoId = await photoRoot.addPhoto(data: picture, name: name) else { return nil }

        let model = MapModel(id: UUID(), name: name, entries: layout.mapEntries(), walls: layout.mapWalls(), degrees: 0, pixelsPerMeter: Double(layout.pixelsPerMeter))
        // The rooms and walls are drawn on the canvas of the picture: it is the size of the map before the photo is
        // installed, so that installing the photo does not stretch them.
        model.width = layout.canvasSize.width
        model.height = layout.canvasSize.height
        await editController.resetImageSize(photoId: photoId, updateModel: model)
        if model.photoId == nil { model.photoId = photoId }

        itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
        // Written now, like its picture: see `saveLandscapeMap`.
        await itemController.save()
        return model.id
    }
}

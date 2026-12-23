// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import PhotoRPG

extension MapRootModel {
    /// Saves a generated landscape as a new Map, also during a game: the painted ground as its picture (a Photo, made here),
    /// a hex grid over all of it, every cell still hidden from the players, and the relief for the 3D table. Nothing stays
    /// behind when the picture cannot be made or written.
    /// - Parameter pictureStore: where the picture goes; `nil` for the library's Photos.
    /// - Returns: the id of the map; `nil` when the picture could not be made or saved.
    @MainActor
    func saveLandscapeMap(
        _ landscape: MapLandscape, name: String, description: String, pictureStore: GeneratedPictureStore? = nil
    ) async -> UUID? {
        guard let picture = await MapLandscapeRenderer.png(of: landscape) else { return nil }
        let addedId = if let pictureStore {
            await pictureStore.add(picture, name)
        } else {
            await photoRoot.addPhoto(data: picture, name: name)
        }
        guard let photoId = addedId else { return nil }

        let settings = landscape.settings
        let canvas = landscape.raster.canvas
        let cells = MapHexGridGeometry.grid(for: MapLandscapeSettings.hexRadius, in: CGRect(origin: .zero, size: canvas))
            .filter { MapHexGridGeometry.hasArea($0.coordinates) }
        let model = MapModel(
            id: UUID(),
            name: name,
            description: description,
            category: .landscape,
            entries: cells,
            // A token that fits into a hex: a normal pin is 44 points wide.
            pinScale: MapLandscapeSettings.hexWidth * 0.7 / 44,
            hexMapScale: MapLandscapeSettings.hexRadius,
            degrees: 0,
            pixelsPerMeter: settings.pixelsPerMeter,
            terrain: landscape.terrain
        )
        // The cells are laid out on the canvas of the picture: it is the size of the map before the photo is installed.
        model.width = canvas.width
        model.height = canvas.height
        await editController.resetImageSize(photoId: photoId, updateModel: model)
        if model.photoId == nil { model.photoId = photoId }
        itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
        return model.id
    }
}

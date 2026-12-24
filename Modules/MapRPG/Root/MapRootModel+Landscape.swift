// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import PhotoRPG

extension MapRootModel {
    /// Saves a generated landscape as a new Map, also during a game: the painted ground as its picture (a Photo, made here),
    /// a hex grid over all of it, every cell still hidden from the players, a room for every village and town, and the relief
    /// for the 3D table. The rooms are shown: the hex fog alone covers them. Nothing stays behind when the picture cannot be
    /// made or written.
    /// - Parameters:
    ///   - places: the words of the settlements, numbered like them from 1; a settlement without words gets no room.
    ///   - languageCode: the language of the words that are not in `places`, such as whether it is a town or a village.
    ///   - pictureStore: where the picture goes; `nil` for the library's Photos.
    /// - Returns: the id of the map; `nil` when the picture could not be made or saved.
    @MainActor
    func saveLandscapeMap(
        _ landscape: MapLandscape, name: String, description: String, places: [Int: MapPlaceWords] = [:],
        languageCode: String? = nil, pictureStore: GeneratedPictureStore? = nil
    ) async -> UUID? {
        let names = landscape.settlements.indices.map { places[$0 + 1]?.name ?? "" }
        guard let picture = await MapLandscapeRenderer.png(of: landscape, names: names) else { return nil }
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
        let rooms = MapGeneratorLanguage.with(code: languageCode) {
            landscape.settlements.enumerated().compactMap { index, settlement -> MapEntryModel? in
                guard let words = places[index + 1] else { return nil }
                let kind = settlement.isTown ? MapGeneratorLanguage.text("Town") : MapGeneratorLanguage.text("Village")
                return MapEntryModel(
                    id: UUID(), name: "\(index + 1). \(words.name)", content: words.content(kind: kind),
                    coordinates: settlement.outline, isShown: true
                )
            }
        }
        let model = MapModel(
            id: UUID(),
            name: name,
            description: description,
            category: .landscape,
            // The rooms lie below the cells, so that a tap on the map still reveals hex by hex.
            entries: rooms + cells,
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

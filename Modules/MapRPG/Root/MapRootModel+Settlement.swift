// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreRPG
import Foundation
import PhotoRPG

extension MapRootModel {
    /// Saves a generated village or city as a new Map, also during a game: its drawn plan as the picture (a Photo, made here),
    /// a room for every important place, already shown to the players, and the buildings for the 3D table. It has no hex grid
    /// and no fill: the players see the whole place. Nothing stays behind when the picture cannot be made or written.
    /// - Parameters:
    ///   - languageCode: the language of the words that are not in `texts`, such as what kind each place is.
    ///   - pictureStore: where the picture goes; `nil` for the library's Photos.
    ///   - mapId: the id the map gets.
    ///   - parentMapId: the map it was opened from.
    /// - Returns: the id of the map; `nil` when the picture could not be made or saved.
    @MainActor
    func saveSettlementMap(
        _ place: MapSettlement, texts: MapPlaceTexts, languageCode: String?, mapId: UUID = UUID(), parentMapId: UUID? = nil,
        pictureStore: GeneratedPictureStore? = nil
    ) async -> UUID? {
        guard let picture = await MapSettlementRenderer.png(of: place) else { return nil }
        let addedId = if let pictureStore {
            await pictureStore.add(picture, texts.title)
        } else {
            await photoRoot.addPhoto(data: picture, name: texts.title)
        }
        guard let photoId = addedId else { return nil }

        let entries = MapGeneratorLanguage.with(code: languageCode) {
            place.places.compactMap { item -> MapEntryModel? in
                guard let words = texts.places[item.number] else { return nil }
                return MapEntryModel(
                    // A picture without numbers has no use for them in the names.
                    id: item.id, name: place.settings.showsNumbers ? "\(item.number). \(words.name)" : words.name,
                    content: words.content(kind: MapGeneratorLanguage.string(item.kind.title)),
                    coordinates: item.outline, isShown: true
                )
            }
        }
        let canvas = place.canvas
        let model = MapModel(
            id: mapId,
            name: texts.title,
            description: texts.summary,
            category: .map,
            entries: entries,
            // A token a little smaller than a house on a large map.
            pinScale: min(max(max(canvas.width, canvas.height) / 2400, 0.7), 1.4),
            degrees: 0,
            pixelsPerMeter: place.settings.pixelsPerMeter,
            terrain: place.terrain
        )
        model.generation = MapGeneratorRecord(
            parentMapId: parentMapId,
            language: languageCode,
            settlement: MapSettlementRecord(
                settings: place.settings,
                places: place.places.map { item in
                    let house = place.buildings.first { $0.placeNumber == item.number }
                    return .init(entryId: item.id, kind: item.kind.rawValue, floors: house?.parts.map(\.floors).max() ?? 1)
                }
            )
        )
        model.generation?.entrancePoint = place.wayOut
        // The rooms are laid out on the canvas of the picture: it is the size of the map before the photo is installed.
        model.width = canvas.width
        model.height = canvas.height
        await editController.resetImageSize(photoId: photoId, updateModel: model)
        if model.photoId == nil { model.photoId = photoId }
        itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
        // Written now, like its picture: see `saveLandscapeMap`.
        await itemController.save()
        return model.id
    }
}

#endif

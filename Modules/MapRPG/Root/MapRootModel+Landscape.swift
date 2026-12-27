// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import PhotoRPG

/// Where a generated landscape belongs, and what it shares with the maps beside it.
struct MapLandscapePlacement: Sendable {
    /// A village a map beside this one has already, with its text as the game master left it.
    struct SharedVillage: Sendable {
        var anchorId: UUID
        var name: String
        var content: String
    }

    var mapId = UUID()
    var parentMapId: UUID?
    /// The first map of the landscape; `nil` when this one is it.
    var worldId: UUID?
    var tileX = 0
    var tileY = 0
    /// The shared villages, in the order of the first settlements of the landscape.
    var villages: [SharedVillage] = []
    /// The ids the rooms of the settlements get, in their order, where something links to them before they are saved.
    var roomIds: [UUID] = []
    /// The hexes of the whole landscape the players have seen already.
    var shownHexes: Set<MapHexCell> = []
}

extension MapRootModel {
    /// Saves a generated landscape as a new Map, also during a game: the painted ground as its picture (a Photo, made here),
    /// a hex grid over all of it, every cell still hidden from the players, a room for every village, town and landmark, and the relief
    /// for the 3D table. The rooms are shown: the hex fog alone covers them. The flashlight mode is on. Nothing stays behind
    /// when the picture cannot be made or written.
    /// - Parameters:
    ///   - places: the words of the settlements, numbered like them from 1; a settlement without words gets no room.
    ///   - languageCode: the language of the words that are not in `places`, such as whether it is a town or a village.
    ///   - placement: the id of the map and what it shares with the maps around it.
    ///   - pictureStore: where the picture goes; `nil` for the library's Photos.
    /// - Returns: the id of the map; `nil` when the picture could not be made or saved.
    @MainActor
    func saveLandscapeMap(
        _ landscape: MapLandscape, name: String, description: String, places: [Int: MapPlaceWords] = [:],
        languageCode: String? = nil, placement: MapLandscapePlacement = MapLandscapePlacement(),
        pictureStore: GeneratedPictureStore? = nil
    ) async -> UUID? {
        let names = landscape.settlements.indices.map { index in
            index < placement.villages.count ? MapDrilldown.unnumbered(placement.villages[index].name) : places[index + 1]?.name ?? ""
        }
        guard let picture = await MapLandscapeRenderer.png(of: landscape) else { return nil }
        let addedId = if let pictureStore {
            await pictureStore.add(picture, name)
        } else {
            await photoRoot.addPhoto(data: picture, name: name)
        }
        guard let photoId = addedId else { return nil }

        let settings = landscape.settings
        let canvas = landscape.raster.canvas
        var cells = MapHexGridGeometry.grid(for: MapLandscapeSettings.hexRadius, in: CGRect(origin: .zero, size: canvas))
            .filter { MapHexGridGeometry.hasArea($0.coordinates) }
        if !placement.shownHexes.isEmpty {
            let step = MapHexCell.step(for: settings.size)
            for index in cells.indices {
                let cell = MapHexCell(of: cells[index].coordinates, radius: MapLandscapeSettings.hexRadius)
                    .moved(columns: placement.tileX * step.columns, rows: placement.tileY * step.rows)
                if placement.shownHexes.contains(cell) { cells[index].isShown = true }
            }
        }

        var villages: [MapLandscapeRecord.Village] = []
        let rooms = MapGeneratorLanguage.with(code: languageCode) {
            landscape.settlements.enumerated().compactMap { index, settlement -> MapEntryModel? in
                let entryId = index < placement.roomIds.count ? placement.roomIds[index] : UUID()
                let shared = index < placement.villages.count ? placement.villages[index] : nil
                let kind = if let landmark = settlement.landmark {
                    MapGeneratorLanguage.string(landmark.title)
                } else if !settlement.isTown {
                    MapGeneratorLanguage.text("Village")
                } else {
                    landscape.settings.scale == .world ? MapGeneratorLanguage.text("City") : MapGeneratorLanguage.text("Town")
                }
                let words = places[index + 1]
                guard shared != nil || words != nil else { return nil }
                villages.append(.init(
                    entryId: entryId, anchorId: shared?.anchorId ?? entryId, center: settlement.center, isTown: settlement.isTown,
                    landmark: settlement.landmark?.rawValue
                ))
                return MapEntryModel(
                    id: entryId, name: "\(index + 1). \(names[index])",
                    content: shared?.content ?? words?.content(kind: kind) ?? "",
                    coordinates: settlement.outline, isShown: true
                )
            }
        }
        let model = MapModel(
            id: placement.mapId,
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
            terrain: landscape.terrain,
            // The players see what their pins reach, hex by hex.
            flashlight: MapFlashlight(isOn: true)
        )
        model.generation = MapGeneratorRecord(
            parentMapId: placement.parentMapId,
            language: languageCode,
            landscape: MapLandscapeRecord(
                settings: settings, worldId: placement.worldId ?? placement.mapId, tileX: placement.tileX, tileY: placement.tileY,
                scaling: landscape.scaling, courses: landscape.courses, roads: landscape.roads, villages: villages,
                water: landscape.water
            )
        )
        // The cells are laid out on the canvas of the picture: it is the size of the map before the photo is installed.
        model.width = canvas.width
        model.height = canvas.height
        await editController.resetImageSize(photoId: photoId, updateModel: model)
        if model.photoId == nil { model.photoId = photoId }
        itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
        // The picture is written already: without this the map waits for the next autosave, and a crash loses it.
        await itemController.save()
        return model.id
    }
}

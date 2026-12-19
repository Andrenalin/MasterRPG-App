// @copyright André Trettin

import CoreRPG
import Foundation
import PhotoRPG

extension MapRootModel {
    /// Saves a generated place as a new Map, also during a game. The map has the drawn plan as its picture (a Photo, made
    /// here), a room entry for every room, corridor and tunnel with its description, a fill entry for what no room covers,
    /// and the walls, doors and windows as its walls. It has no hex grid. Nothing stays behind when the picture cannot be written.
    /// - Returns: the id of the new map; `nil` when the picture could not be made or saved.
    @MainActor
    func saveGeneratedMap(_ result: MapGeneratorResult) async -> UUID? {
        let layout = RoomScanLayout(plan: result.plan, pixelsPerMeter: result.pixelsPerMeter)
        guard let picture = MapGeneratorImageRenderer.pngData(of: layout, picture: result.picture),
              let photoId = await photoRoot.addPhoto(data: picture, name: result.title) else { return nil }

        var entries = layout.mapEntries()
        for index in entries.indices {
            guard let room = result.room(entries[index].id) else { continue }
            entries[index].name = result.displayName(of: room)
            entries[index].content = result.entryContent(of: room)
        }
        // What no room covers is a fill: fog for the players, so that the shape of the place does not show, and invisible to
        // the game master.
        let surroundings = MapGeneratorSurroundings.coordinates(canvas: layout.canvasSize, rooms: layout.rooms.map(\.outline))
        if !surroundings.isEmpty {
            entries.append(MapEntryModel(id: UUID(), name: "", content: "", coordinates: surroundings, roomType: .fill, displayState: DisplayStateMask.groupHidden.rawValue))
        }
        let model = MapModel(
            id: UUID(),
            name: result.title,
            description: result.summary,
            tags: [],
            category: result.settings.structure == .building ? .building : .dungeon,
            entries: entries,
            walls: layout.mapWalls(),
            degrees: 0
        )
        // The rooms and walls are drawn on the canvas of the picture: it is the size of the map before the photo is
        // installed, so that installing the photo does not stretch them.
        model.width = layout.canvasSize.width
        model.height = layout.canvasSize.height
        await editController.resetImageSize(photoId: photoId, updateModel: model)
        if model.photoId == nil { model.photoId = photoId }
        itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
        return model.id
    }
}

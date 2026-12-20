// @copyright André Trettin

import CoreRPG
import Foundation
import PhotoRPG

extension MapRootModel {
    /// One floor of a generated place, made into a map but not saved yet.
    private struct GeneratedFloor {
        var story: Int
        var layout: RoomScanLayout
        var picture: Data
        var entries: [MapEntryModel]
        var name: String
    }

    /// Saves a generated place as new Maps, also during a game: one map for every floor. A map has the drawn plan of its floor
    /// as its picture (a Photo, made here), a room entry for every room, corridor and tunnel of the floor with its
    /// description, a fill entry for what no room covers, and the walls, doors and windows as its walls. It has no hex grid. The
    /// stairs of one floor link to the stairs of the next, in both directions. Nothing stays behind when a picture cannot be
    /// written.
    /// - Returns: the id of the first map (the ground floor); `nil` when a picture could not be made or saved.
    @MainActor
    func saveGeneratedMap(_ result: MapGeneratorResult) async -> UUID? {
        let stories = result.stories
        let storyOfSurface = RoomScanLayout.stories(of: result.plan)
        var floors: [GeneratedFloor] = []
        for story in stories {
            let plan = RoomScanPlan(
                rooms: result.plan.rooms.filter { $0.story == story },
                surfaces: result.plan.surfaces.filter { (storyOfSurface[$0.id] ?? 0) == story },
                furniture: result.plan.furniture.filter { $0.story == story }
            )
            let layout = RoomScanLayout(plan: plan, pixelsPerMeter: result.pixelsPerMeter)
            var picture = result.picture
            picture.storyLabels = picture.storyLabels.filter { $0.key == story }
            picture.showsDoors = false
            guard let data = MapGeneratorImageRenderer.pngData(of: layout, picture: picture) else { return nil }
            // A cave's wall is one polygon along its outline, not a rectangle for every stretch of it.
            var entries = layout.mapEntries(joinsWalls: result.settings.structure == .cave)
            for index in entries.indices {
                guard let room = result.room(entries[index].id) else { continue }
                entries[index].name = result.displayName(of: room)
            }
            let name = stories.count > 1
                ? "\(result.title) – \(result.picture.storyLabels[story] ?? String(story))"
                : result.title
            floors.append(GeneratedFloor(story: story, layout: layout, picture: data, entries: entries, name: name))
        }

        // The maps first, so that a link can name the room of another one.
        var models: [MapModel] = []
        for floor in floors {
            guard let photoId = await photoRoot.addPhoto(data: floor.picture, name: floor.name) else { return nil }
            let layout = floor.layout
            var entries = floor.entries
            // What no room covers is a fill: fog for the players, so that the shape of the place does not show, and
            // invisible to the game master.
            let surroundings = MapGeneratorSurroundings.coordinates(canvas: layout.canvasSize, rooms: layout.rooms.map(\.outline))
            if !surroundings.isEmpty {
                entries.append(MapEntryModel(id: UUID(), name: "", content: "", coordinates: surroundings, roomType: .fill, displayState: DisplayStateMask.groupHidden.rawValue))
            }
            let model = MapModel(
                id: UUID(),
                name: floor.name,
                description: result.summary,
                tags: [],
                category: result.settings.structure == .building ? .building : .dungeon,
                entries: entries,
                walls: layout.mapWalls(),
                degrees: 0,
                pixelsPerMeter: Double(layout.pixelsPerMeter)
            )
            // The rooms and walls are drawn on the canvas of the picture: it is the size of the map before the photo is
            // installed, so that installing the photo does not stretch them.
            model.width = layout.canvasSize.width
            model.height = layout.canvasSize.height
            await editController.resetImageSize(photoId: photoId, updateModel: model)
            if model.photoId == nil { model.photoId = photoId }
            models.append(model)
        }

        // The texts of the rooms, with a link to the other floor where a staircase leads there.
        var mapOfRoom: [UUID: MapModel] = [:]
        for model in models {
            for entry in model.entries where result.room(entry.id) != nil { mapOfRoom[entry.id] = model }
        }
        for model in models {
            for index in model.entries.indices {
                let entryId = model.entries[index].id
                guard let room = result.room(entryId) else { continue }
                var links: [UUID: String] = [:]
                for exit in room.exits {
                    guard let target = mapOfRoom[exit.roomId], target.id != model.id else { continue }
                    links[exit.roomId] = target.url(linkNumber: 0, entryId: exit.roomId)
                }
                model.entries[index].content = result.entryContent(of: room, links: links)
            }
        }
        for model in models {
            itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
        }
        return models.first?.id
    }
}

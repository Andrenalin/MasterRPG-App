// @copyright André Trettin

import CharacterRPG
import CoreRPG
import Foundation
import PhotoRPG

extension MapRootModel {
    /// One floor of a generated place, made into a map but not saved yet.
    private struct GeneratedFloor: Sendable {
        var story: Int
        var layout: RoomScanLayout
        var entries: [MapEntryModel]
        /// The outline of the fill for what no room covers; empty when the rooms cover everything.
        var surroundings: [CGPoint]
        var name: String
    }

    /// Where the pictures of a generated place go, and how they are taken back when the place cannot be saved whole.
    struct GeneratedPictureStore {
        var add: @MainActor (Data, String) async -> UUID?
        var remove: @MainActor (UUID) async -> Void
    }

    /// The layout, the entries and the fill of every floor: geometry only, off the main actor.
    @concurrent
    nonisolated private static func floors(of result: MapGeneratorResult) async -> [GeneratedFloor] {
        let stories = result.stories
        let storyOfSurface = RoomScanLayout.stories(of: result.plan)
        return stories.map { story in
            let plan = RoomScanPlan(
                rooms: result.plan.rooms.filter { $0.story == story },
                surfaces: result.plan.surfaces.filter { (storyOfSurface[$0.id] ?? 0) == story },
                furniture: result.plan.furniture.filter { $0.story == story }
            )
            let layout = RoomScanLayout(plan: plan, pixelsPerMeter: result.pixelsPerMeter)
            // A cave's wall is one polygon along its outline, not a rectangle for every stretch of it.
            var entries = layout.mapEntries(joinsWalls: result.settings.structure == .cave)
            for index in entries.indices {
                guard let room = result.room(entries[index].id) else { continue }
                entries[index].name = result.displayName(of: room)
            }
            let name = stories.count > 1
                ? "\(result.title) – \(result.picture.storyLabels[story] ?? String(story))"
                : result.title
            let surroundings = MapGeneratorSurroundings.coordinates(canvas: layout.canvasSize, rooms: layout.rooms.map(\.outline))
            return GeneratedFloor(story: story, layout: layout, entries: entries, surroundings: surroundings, name: name)
        }
    }

    /// Saves a generated place as new Maps, also during a game: one map for every floor. A map has the drawn plan of its floor
    /// as its picture (a Photo, made here), a room entry for every room, corridor and tunnel of the floor with its
    /// description, a fill entry for what no room covers, and the walls, doors and windows as its walls. It has no hex grid. The
    /// stairs of one floor link to the stairs of the next, in both directions. Nothing stays behind when a picture cannot be
    /// made or written: the pictures of the floors before it are deleted again.
    /// - Returns: the id of the first map (the ground floor); `nil` when a picture could not be made or saved.
    @MainActor
    func saveGeneratedMap(_ result: MapGeneratorResult, languageCode: String? = nil) async -> UUID? {
        await saveGeneratedPlace(result, languageCode: languageCode)?.mapIds.first
    }

    /// `saveGeneratedMap` that gives every map it made, and adds what `fill` holds to the rooms before they are saved: more
    /// text in a room's entry, and hidden pins standing in the room.
    @MainActor
    func saveGeneratedPlace(
        _ result: MapGeneratorResult, fill: MapPlaceFill = MapPlaceFill(), pictureStore: GeneratedPictureStore? = nil,
        mainMapId: UUID? = nil, parentMapId: UUID? = nil, languageCode: String? = nil
    ) async -> MapPlaceSaved? {
        let store = pictureStore ?? GeneratedPictureStore(
            add: { [photoRoot] data, name in await photoRoot.addPhoto(data: data, name: name) },
            remove: { [photoRoot] id in await photoRoot.editControllable.delete(itemId: id) }
        )
        let floors = await Self.floors(of: result)
        // Every picture is drawn before anything is saved; only the drawing needs the main actor.
        var pictures: [Data] = []
        for floor in floors {
            var picture = result.picture
            picture.storyLabels = picture.storyLabels.filter { $0.key == floor.story }
            picture.showsDoors = false
            guard let data = await MapGeneratorImageRenderer.encodedPng(of: floor.layout, picture: picture) else { return nil }
            pictures.append(data)
        }

        // The maps first, so that a link can name the room of another one.
        var models: [MapModel] = []
        var photoIds: [UUID] = []
        for (floor, picture) in zip(floors, pictures) {
            guard let photoId = await store.add(picture, floor.name) else {
                for id in photoIds { await store.remove(id) }
                return nil
            }
            photoIds.append(photoId)
            let layout = floor.layout
            var entries = floor.entries
            // What no room covers is a fill: fog for the players, so that the shape of the place does not show, and
            // invisible to the game master.
            if !floor.surroundings.isEmpty {
                entries.append(MapEntryModel(id: UUID(), name: "", content: "", coordinates: floor.surroundings, roomType: .fill, displayState: DisplayStateMask.groupHidden.rawValue))
            }
            let model = MapModel(
                // The first floor is the one that opens.
                id: models.isEmpty ? mainMapId ?? UUID() : UUID(),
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
            model.generation = MapGeneratorRecord(parentMapId: parentMapId, language: languageCode, place: result.settings)
            model.generation?.entranceRoomId = entries.first { result.room($0.id)?.entrance != nil }?.id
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
                var content = result.entryContent(of: room, links: links)
                if let extra = fill.roomText[entryId], !extra.isEmpty { content += content.isEmpty ? extra : "\n\n" + extra }
                model.entries[index].content = content
            }
            model.mapPins = hiddenPins(for: model, fill: fill)
        }
        for model in models {
            itemController.replaceImportedModel(model: model, isInsert: true, forceSave: true)
        }
        // Written now, like their pictures: see `saveLandscapeMap`.
        await itemController.save()
        guard let first = models.first else { return nil }
        return MapPlaceSaved(
            mapIds: models.map(\.id), mapOfRoom: mapOfRoom.mapValues(\.id), mainMapId: first.id,
            mapNames: Dictionary(uniqueKeysWithValues: models.map { ($0.id, $0.name) }),
            photoIds: models.compactMap(\.photoId)
        )
    }

    /// The pins of `fill` standing in their rooms of `model`: not shown to the players, named like their Character and with
    /// its portrait, side by side inside the room.
    @MainActor
    private func hiddenPins(for model: MapModel, fill: MapPlaceFill) -> [MapPinModel] {
        var pins: [MapPinModel] = []
        for entry in model.entries {
            guard let wanted = fill.pins[entry.id], !wanted.isEmpty else { continue }
            var made: [MapPinModel] = []
            for pin in wanted {
                let name = characterRoot.linkControllable.name(for: pin.characterId)
                let photoId = characterRoot.valueGameControllable.imageIds(for: pin.characterId).first
                for _ in 0..<min(max(pin.count, 1), 12) {
                    made.append(MapPinModel(
                        id: UUID(), name: name, color: .random, photoId: photoId, characterId: pin.characterId, size: .normal,
                        isShown: false
                    ))
                }
            }
            pins += MapPinPlacement.cascade(pins: made, in: entry, pinScale: model.pinScale, occupied: pins.map(\.location))
        }
        return pins
    }
}

// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
#if !os(tvOS)
import GeneratorRPG
#endif

// "Generate Room": the room being edited gets what the map generator gives the rooms of a place. The sheet asks what kind of
// room it is, and how large when the map has no scale; the room then gets a new description and inventory, new furniture, a
// ceiling height, and textures for its floor, its walls and its doors. What it had is replaced, in one undoable step.

extension MapEditController {
    /// Opens the sheet of "Generate Room" for a room.
    @MainActor
    func beginGeneratingRoom(entryId: UUID, editorModel: MapEditorSession) {
        guard editorModel.mapMode == .edit, let copy = editorModel.workingCopy else { return }
        synchronizeWorkingCopy(editorModel: editorModel)
        guard let room = copy.entries.first(where: { $0.id == entryId && $0.isRoom && $0.coordinates.count >= 3 }) else { return }
        editorModel.roomGeneration.begin(
            roomId: entryId, name: room.name, isBuilding: copy.category == .building, needsScale: copy.pixelsPerMeter <= 0,
            period: MapFurnitureKind.period(of: copy.entries.compactMap(\.furnitureKind))
        )
    }

    @concurrent
    nonisolated private static func makeRoom(
        outline: [CGPoint], doors: [[CGPoint]], windows: [[CGPoint]], kind: MapGeneratorKind,
        settings: MapGeneratorSettings, pixelsPerMeter: Double, seed: UInt64
    ) async -> MapRoomGeneration {
        MapRoomGenerator.generate(
            outline: outline, doors: doors, windows: windows, kind: kind,
            settings: settings, pixelsPerMeter: pixelsPerMeter, seed: seed
        )
    }

    /// Makes a room of the map as a room of `kind`.
    /// - Parameters:
    ///   - metersAcross: The length of the room's longest side, which gives a map without a scale its scale.
    ///   - seed: Which room comes out; the same seed makes the same room.
    ///   - usesWriter: Whether the writing model describes the room when there is one; tests leave it out.
    /// - Returns: how it went; `nil` when nothing was done: no such room, no scale to go by, or the map changed meanwhile.
    @MainActor
    @discardableResult
    func generateRoom(
        entryId: UUID, kind: MapGeneratorKind, metersAcross: Double?, seed: UInt64 = .random(in: .min ... .max),
        usesWriter: Bool = true, editorModel: MapEditorSession
    ) async -> MapRoomGeneration.Verdict? {
        guard editorModel.mapMode == .edit, let copy = editorModel.workingCopy else { return nil }
        synchronizeWorkingCopy(editorModel: editorModel)
        guard let room = copy.entries.first(where: { $0.id == entryId && $0.isRoom && $0.coordinates.count >= 3 }) else { return nil }

        var scale = copy.pixelsPerMeter
        if scale <= 0 {
            // The longer side of the room's box is the length the game master gave.
            let xs = room.coordinates.map(\.x)
            let ys = room.coordinates.map(\.y)
            let longest = max((xs.max() ?? 0) - (xs.min() ?? 0), (ys.max() ?? 0) - (ys.min() ?? 0))
            guard let metersAcross, metersAcross > 0, longest > 0 else { return nil }
            scale = Double(longest) / metersAcross
        }

        let entries = copy.entries
        let outline = room.coordinates
        let doorIds = MapRoomStructures.ids(of: .door, along: outline, in: entries, fallbackThickness: scale * 0.15)
        let windowIds = MapRoomStructures.ids(of: .window, along: outline, in: entries, fallbackThickness: scale * 0.15)
        let wallIds = MapRoomStructures.ids(of: .wall, along: outline, in: entries, fallbackThickness: scale * 0.15)
        func polygons(_ ids: [UUID]) -> [[CGPoint]] {
            entries.filter { ids.contains($0.id) }.map(\.coordinates)
        }
        let settings = MapRoomGenerator.settings(isBuilding: copy.category == .building, period: editorModel.roomGeneration.period)
        // Furnishing a large room takes seconds: off the main actor, so the sheet stays responsive.
        let generation = await Self.makeRoom(
            outline: outline, doors: polygons(doorIds), windows: polygons(windowIds), kind: kind,
            settings: settings, pixelsPerMeter: scale, seed: seed
        )

        // The writing model's words, when there is one: its description and inventory replace the tables'. The name stays.
        var text = generation.text
        var inventory = generation.inventory
        var writtenName = ""
#if !os(tvOS)
        if usesWriter, MapRoomWriter.isAvailable {
            let request = MapRoomWriterRequest(
                place: settings.purpose.englishName,
                structure: settings.structure == .building ? "building" : "dungeon",
                condition: settings.condition.englishName,
                idea: copy.name,
                // Picked like the generator's: with the script, so Traditional Chinese is asked for as such.
                language: OutputLanguage.forCurrentLocale().englishName,
                rooms: [
                    MapRoomWriterRequest.Room(
                        number: 1, kind: kind.englishName, floor: "", neighbors: [], furniture: generation.furnitureKinds.countedEnglishNames
                    )
                ],
                setting: settings.period.englishName
            )
            if let written = try? await MapRoomWriter().write(request), let result = written.rooms[1] {
                text = result.text
                if !result.inventory.isEmpty { inventory = result.inventory }
                writtenName = result.name
            } else {
                // The room keeps the generator's words; the note afterwards says so.
                editorModel.roomGeneration.writerFailed = true
            }
        }
#endif
        // The model took its time: the user may have left the map or the room meanwhile.
        guard !Task.isCancelled, editorModel.mapMode == .edit, editorModel.workingCopy === copy else { return nil }
        synchronizeWorkingCopy(editorModel: editorModel)
        guard var updated = copy.entries.first(where: { $0.id == entryId && $0.isRoom }) else { return nil }

        // The old furniture of the room goes, the new stands in its place.
        let path = CGMutablePath()
        path.addLines(between: outline)
        path.closeSubpath()
        let oldFurniture = Set(copy.entries.filter { entry in
            guard entry.isFurniture, entry.coordinates.count >= 3 else { return false }
            let sum = entry.coordinates.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
            let center = CGPoint(x: sum.x / CGFloat(entry.coordinates.count), y: sum.y / CGFloat(entry.coordinates.count))
            return path.contains(center)
        }.map(\.id))
        copy.entries.removeAll { oldFurniture.contains($0.id) }
        copy.entries.append(contentsOf: generation.furniture)

        copy.pixelsPerMeter = scale
        updated.content = MapRoomGenerator.content(text: text, inventory: inventory, ceiling: generation.ceiling)
        if updated.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            updated.name = writtenName.isEmpty ? String(localized: kind.profile.name) : writtenName
        }
        updated.textureId = MapSystemTexture.id(of: generation.floorTexture)
        store(updated, in: copy, editorModel: editorModel)

        // The walls are as high as the ceiling, the doors as high as a door is, or as the ceiling lets them be.
        let ceiling = generation.ceiling * scale
        let doorTop = min(MapRoomGenerator.doorHeight, max(generation.ceiling - 0.15, 0.5)) * scale
        for id in wallIds {
            guard var wall = copy.entries.first(where: { $0.id == id }) else { continue }
            wall.standingHeight = ceiling
            wall.textureId = generation.wallTexture.map(MapSystemTexture.id(of:)) ?? wall.textureId
            store(wall, in: copy, editorModel: editorModel)
        }
        for id in doorIds {
            guard var door = copy.entries.first(where: { $0.id == id }) else { continue }
            door.standingHeight = doorTop
            door.textureId = generation.doorTexture.map(MapSystemTexture.id(of:)) ?? door.textureId
            store(door, in: copy, editorModel: editorModel)
        }
        editorModel.selectStructures([])
        syncDisplayEntries(from: copy, editorModel: editorModel)
        recordMutation(String(localized: "Generate room", bundle: .module), editorModel: editorModel)
        return generation.verdict
    }
}

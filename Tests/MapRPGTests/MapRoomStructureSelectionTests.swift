// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import SwiftUI
import Testing

@testable import MapRPG

/// Textures on the walls of generated maps, the scan copying texture and height, a room's walls picked together, and
/// "Generate Room".
@MainActor
@Suite("Walls of a room, textures of generated walls and Generate Room")
struct MapRoomStructureSelectionTests {
    /// A room 400 by 300 units, walls 12 units thick on its outline, one door in the top wall, and a wall far away.
    private struct Fixture {
        var room = MapEntryModel(
            id: UUID(), name: "Kitchen", content: "old text", coordinates: [
                CGPoint(x: 100, y: 100), CGPoint(x: 500, y: 100), CGPoint(x: 500, y: 400), CGPoint(x: 100, y: 400)
            ]
        )
        var top = UUID()
        var bottom = UUID()
        var left = UUID()
        var right = UUID()
        var door = UUID()
        var far = UUID()
        var stub = UUID()

        var entries: [MapEntryModel] {
            func wall(_ id: UUID, _ from: CGPoint, _ to: CGPoint, type: MapRoomType = .wall) -> MapEntryModel {
                MapEntryModel(
                    id: id, name: "", content: "",
                    coordinates: MapStructureShape.rectangle(from: from, to: to, thickness: 12), roomType: type
                )
            }
            return [
                room,
                wall(top, CGPoint(x: 100, y: 100), CGPoint(x: 500, y: 100)),
                wall(bottom, CGPoint(x: 100, y: 400), CGPoint(x: 500, y: 400)),
                wall(left, CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 400)),
                wall(right, CGPoint(x: 500, y: 100), CGPoint(x: 500, y: 400)),
                wall(door, CGPoint(x: 280, y: 100), CGPoint(x: 330, y: 100), type: .door),
                wall(far, CGPoint(x: 800, y: 800), CGPoint(x: 1000, y: 800)),
                // Ends on the top wall from the outside: not along the room.
                wall(stub, CGPoint(x: 300, y: 10), CGPoint(x: 300, y: 94))
            ]
        }
    }

    private struct Context {
        let controller: MapEditController
        let session: MapEditorSession
        let map: MapModel
    }

    private func makeContext(entries: [MapEntryModel], pixelsPerMeter: Double = 0) -> Context {
        let map = MapModel(
            id: UUID(), name: "Walls", entries: entries,
            displayConfig: DisplayConfigModel(id: UUID(), tileCoordinates: [], border: DisplayBorderViewModel(id: UUID())),
            width: 1200, height: 900, mapPins: [], pixelsPerMeter: pixelsPerMeter
        )
        let root = MapRootModel.previewFixture(models: [map])
        root.editController.setCurrentItem(model: map)
        let controller = MapEditController(editController: root.editController)
        let session = MapEditorSession(
            map: map, image: AKImage(), photoDegrees: 0, containerSize: CGSize(width: 1200, height: 900),
            configuration: MapEditorConfiguration(mode: .edit, displayMode: .master)
        )
        controller.prepareWorkingCopy(from: map, editorModel: session)
        session.resetEntries(newEntries: map.entries, map: map, appliesFocus: false)
        controller.prepareWorkingCopy(from: map, editorModel: session)
        session.resetEntries(newEntries: map.entries, map: map, appliesFocus: false)
        controller.changeMap(map: map, currentEntryId: nil, editorModel: session)
        let router = MapEditorActionRouter(
            session: session, editController: root.editController, mapEditController: controller, map: map, root: root
        )
        session.installActionRouter(router)
        return Context(controller: controller, session: session, map: map)
    }

    // MARK: - Textures of generated walls

    @Test("Walls and doors of a generated place have a texture of the app, windows have none", arguments: [
        MapGeneratorStructure.building, .dungeon, .cave
    ])
    func generatedWallsAreTextured(structure: MapGeneratorStructure) throws {
        var settings = MapGeneratorSettings()
        settings.structure = structure
        settings.purpose = MapGeneratorPurpose.purposes(for: structure)[0]
        settings.roomCount = 8
        settings.seed = 4
        let result = MapGeneratorBuilder.generate(settings.normalized())
        let layout = RoomScanLayout(plan: result.plan, pixelsPerMeter: result.pixelsPerMeter)
        let entries = layout.mapEntries(joinsWalls: structure == .cave)

        let walls = entries.filter { $0.roomType == .wall }
        #expect(!walls.isEmpty)
        #expect(walls.allSatisfy { $0.textureId.map(MapSystemTexture.isSystem) == true }, "every wall has a texture of the app")
        let doors = entries.filter { $0.roomType == .door }
        #expect(doors.allSatisfy { $0.textureId.map(MapSystemTexture.isSystem) == true })
        #expect(entries.filter { $0.roomType == .window }.allSatisfy { $0.textureId == nil }, "a window is glass")
        if structure == .cave {
            #expect(walls.allSatisfy { $0.textureId == MapSystemTexture.id(of: .rock) })
        }
    }

    // MARK: - The scan copies the example

    @Test("The shape a scan looks for hands its texture and height to what the scan finds")
    func scanCopiesTextureAndHeight() throws {
        var example = MapEntryModel(id: UUID(), name: "", content: "", coordinates: [], roomType: .window)
        #expect(MapWallSample(of: example) == nil, "an example without texture and height gives nothing to copy")
        example.textureId = UUID()
        example.standingHeight = 42
        example.standingBase = 9
        let sample = try #require(MapWallSample(of: example))

        let model = MapWallSuggestionModel()
        model.sample = sample
        model.beginScan(as: .window)
        model.appendPending([CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 3), CGPoint(x: 0, y: 3)])
        let found = try #require(model.pending.first)
        #expect(found.textureId == example.textureId)
        #expect(found.standingHeight == 42)
        #expect(found.standingBase == 9)

        model.beginScan(as: .wall)
        model.appendPending([CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 3), CGPoint(x: 0, y: 3)])
        #expect(model.pending.last?.textureId == nil, "a sample of a window is not for walls")
    }

    @Test("The sample of the editor is the wall being edited, else the last wall of the type")
    func editorSample() throws {
        var fixture = Fixture()
        fixture.room.name = "Room"
        var entries = fixture.entries
        let textureId = MapSystemTexture.id(of: .brick)
        let index = try #require(entries.firstIndex { $0.id == fixture.right })
        entries[index].textureId = textureId
        entries[index].standingHeight = 77
        let context = makeContext(entries: entries)
        context.controller.changeDrawingType(.wall, editorModel: context.session)
        // The last wall of the map is the far one, which has neither.
        #expect(context.controller.wallSuggestionSample(editorModel: context.session) == nil)

        context.controller.beginEditingEntry(fixture.right, editorModel: context.session)
        let sample = try #require(context.controller.wallSuggestionSample(editorModel: context.session))
        #expect(sample.textureId == textureId)
        #expect(sample.standingHeight == 77)
    }

    // MARK: - The walls of a room

    @Test("The walls and doors along a room's outline belong to it, a wall that only ends at it does not")
    func wallsAlongARoom() {
        let fixture = Fixture()
        let outline = fixture.room.coordinates
        let walls = MapRoomStructures.ids(of: .wall, along: outline, in: fixture.entries, fallbackThickness: 12)
        #expect(Set(walls) == [fixture.top, fixture.bottom, fixture.left, fixture.right])
        #expect(MapRoomStructures.ids(of: .door, along: outline, in: fixture.entries, fallbackThickness: 12) == [fixture.door])
        #expect(MapRoomStructures.ids(of: .window, along: outline, in: fixture.entries, fallbackThickness: 12).isEmpty)
    }

    @Test("A room's walls are picked together: the editor switches to walls, puts the room down and highlights them")
    func selectingAllWalls() throws {
        let fixture = Fixture()
        let context = makeContext(entries: fixture.entries)
        context.controller.beginEditingEntry(fixture.room.id, editorModel: context.session)

        let count = context.controller.selectStructures(of: .wall, alongRoom: fixture.room.id, editorModel: context.session)

        #expect(count == 4)
        #expect(Set(context.session.selectedStructureIds) == [fixture.top, fixture.bottom, fixture.left, fixture.right])
        #expect(context.session.drawingType == .wall)
        #expect(context.session.editEntries.entries.isEmpty, "the room is put down")

        // Doors next: the type changes, so the walls are let go.
        #expect(context.controller.selectStructures(of: .door, alongRoom: fixture.room.id, editorModel: context.session) == 1)
        #expect(context.session.selectedStructureIds == [fixture.door])
        #expect(context.session.drawingType == .door)

        // A tap on the map ends the selection.
        context.session.clearSelections()
        #expect(context.session.selectedStructureIds.isEmpty)
    }

    @Test("Texture, height and delete act on every picked wall in one undo step")
    func actingOnTheGroup() throws {
        let fixture = Fixture()
        let context = makeContext(entries: fixture.entries)
        context.controller.selectStructures(of: .wall, alongRoom: fixture.room.id, editorModel: context.session)
        let ids = context.session.selectedStructureIds
        let textureId = MapSystemTexture.id(of: .stoneBlocks)

        #expect(context.controller.setStructureTexture(textureId, entryIds: ids, editorModel: context.session))
        let copy = try #require(context.session.workingCopy)
        #expect(ids.allSatisfy { copy[$0].textureId == textureId })
        #expect(copy[fixture.far].textureId == nil, "a wall that is not picked is left alone")
        #expect(!context.controller.setStructureTexture(textureId, entryIds: ids, editorModel: context.session), "nothing changed")

        let before = ids.map { MapStructureShape.height(of: copy[$0], forCanvas: context.session.canvasSize) }
        #expect(context.controller.stepStructureHeight(higher: true, entryIds: ids, editorModel: context.session))
        let after = ids.map { MapStructureShape.height(of: copy[$0], forCanvas: context.session.canvasSize) }
        #expect(zip(before, after).allSatisfy { $1 == $0 * MapStructureShape.heightStep })

        #expect(context.controller.undo(editorModel: context.session), "one step for all of them")
        #expect(ids.allSatisfy { context.session.workingCopy?[$0].standingHeight == nil })
        #expect(ids.allSatisfy { context.session.workingCopy?[$0].textureId == textureId })

        #expect(context.controller.deleteStructures(entryIds: ids, editorModel: context.session))
        #expect(context.session.workingCopy?.entries.contains { ids.contains($0.id) } == false)
        #expect(context.session.selectedStructureIds.isEmpty)
        #expect(context.controller.undo(editorModel: context.session))
        #expect(context.session.workingCopy?.entries.filter { ids.contains($0.id) }.count == 4)
    }

    // MARK: - Generate Room

    @Test("A room is furnished inside its outline, the same seed makes the same room")
    func generatedRoom() throws {
        let fixture = Fixture()
        // 400 by 300 units at 50 units a meter: 8 by 6 meters.
        let settings = MapRoomGenerator.settings(isBuilding: true)
        let first = MapRoomGenerator.generate(
            outline: fixture.room.coordinates, doors: [fixture.entries[5].coordinates], windows: [], kind: .bedroom,
            settings: settings, pixelsPerMeter: 50, seed: 11
        )
        let again = MapRoomGenerator.generate(
            outline: fixture.room.coordinates, doors: [fixture.entries[5].coordinates], windows: [], kind: .bedroom,
            settings: settings, pixelsPerMeter: 50, seed: 11
        )

        // The entries carry clocks of their own; what they hold is what has to be the same.
        #expect(first.furniture.count == again.furniture.count)
        #expect(zip(first.furniture, again.furniture).allSatisfy { $0.id == $1.id && $0.isSame($1) })
        #expect(first.text == again.text)
        #expect(first.inventory == again.inventory)
        #expect(first.ceiling == again.ceiling)
        #expect(first.verdict == .generated)
        #expect(first.furniture.contains { $0.furnitureKind == .bed })
        let path = CGMutablePath()
        path.addLines(between: fixture.room.coordinates)
        path.closeSubpath()
        for piece in first.furniture {
            #expect(piece.coordinates.allSatisfy { path.contains($0) || abs($0.x - 100) < 1 || abs($0.y - 100) < 1 }, "\(piece.name) lies in the room")
            #expect(piece.textureId.map(MapSystemTexture.isSystem) == true)
        }
        #expect(first.area == 48)
        #expect((2.3...3.1).contains(first.ceiling))
        #expect(first.floorTexture == MapGeneratorFloorTexture.texture(of: .bedroom, settings: settings))
    }

    @Test("A room that is too small or too large gets texts and textures, no furniture")
    func roomSizeLimits() {
        let settings = MapRoomGenerator.settings(isBuilding: false)
        let small = [CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 0), CGPoint(x: 50, y: 50), CGPoint(x: 0, y: 50)]
        let tiny = MapRoomGenerator.generate(outline: small, doors: [], windows: [], kind: .bedroom, settings: settings, pixelsPerMeter: 50, seed: 1)
        #expect(tiny.verdict == .tooSmall)
        #expect(tiny.furniture.isEmpty)
        #expect(!tiny.text.isEmpty)

        let huge = MapRoomGenerator.generate(outline: small, doors: [], windows: [], kind: .bedroom, settings: settings, pixelsPerMeter: 1, seed: 1)
        #expect(huge.verdict == .tooLarge)
        #expect(huge.furniture.isEmpty)
    }

    @Test("The name of a room says its kind")
    func kindFromName() {
        #expect(MapRoomGenerator.kind(named: "3. Kitchen") == .kitchen)
        #expect(MapRoomGenerator.kind(named: "Great Hall") == .greatHall, "the longest name wins")
        #expect(MapRoomGenerator.kind(named: "xyz") == nil)
    }

    @Test("Generate Room replaces the text and the furniture, textures the walls and doors, and is one undo step")
    func generateRoom() async throws {
        let fixture = Fixture()
        var entries = fixture.entries
        // An old chair in the room, and one outside it.
        let oldChair = MapEntryModel(
            id: UUID(), name: "Chair", content: "", coordinates: [
                CGPoint(x: 150, y: 150), CGPoint(x: 170, y: 150), CGPoint(x: 170, y: 170), CGPoint(x: 150, y: 170)
            ], roomType: .furniture, furnitureKind: .chair
        )
        let outsideChair = MapEntryModel(
            id: UUID(), name: "Chair", content: "", coordinates: [
                CGPoint(x: 800, y: 500), CGPoint(x: 820, y: 500), CGPoint(x: 820, y: 520), CGPoint(x: 800, y: 520)
            ], roomType: .furniture, furnitureKind: .chair
        )
        entries += [oldChair, outsideChair]
        let context = makeContext(entries: entries, pixelsPerMeter: 50)

        let verdict = await context.controller.generateRoom(
            entryId: fixture.room.id, kind: .kitchen, metersAcross: nil, seed: 5, usesWriter: false, editorModel: context.session
        )

        #expect(verdict == .generated)
        let copy = try #require(context.session.workingCopy)
        let room = copy[fixture.room.id]
        #expect(!room.content.contains("old text"))
        #expect(room.content.contains("Ceiling"))
        #expect(room.name == "Kitchen", "the name stays")
        #expect(room.textureId.map(MapSystemTexture.isSystem) == true, "a floor")
        #expect(copy.entries.contains { $0.id == outsideChair.id }, "furniture outside the room stays")
        #expect(!copy.entries.contains { $0.id == oldChair.id }, "furniture of the room is replaced")
        #expect(copy.entries.contains { $0.isFurniture && $0.id != outsideChair.id })

        let ceiling = try #require(copy[fixture.top].standingHeight)
        #expect(ceiling >= 2.3 * 50 && ceiling <= 3.1 * 50)
        #expect(copy[fixture.left].standingHeight == ceiling)
        #expect(copy[fixture.top].textureId.map(MapSystemTexture.isSystem) == true)
        let doorTop = try #require(copy[fixture.door].standingHeight)
        #expect(doorTop <= 2.1 * 50 + 0.001)
        #expect(copy[fixture.door].textureId.map(MapSystemTexture.isSystem) == true)
        #expect(copy[fixture.far].textureId == nil, "walls of other rooms stay")

        #expect(context.controller.undo(editorModel: context.session), "one undo step")
        let restored = try #require(context.session.workingCopy)
        #expect(restored[fixture.room.id].content == "old text")
        #expect(restored.entries.contains { $0.id == oldChair.id })
        #expect(restored[fixture.top].textureId == nil)
    }

    @Test("A map without a scale takes it from the length given, and keeps it; without the length nothing happens")
    func generateRoomAsksForTheScale() async throws {
        let fixture = Fixture()
        let context = makeContext(entries: fixture.entries)

        #expect(await context.controller.generateRoom(
            entryId: fixture.room.id, kind: .kitchen, metersAcross: nil, usesWriter: false, editorModel: context.session
        ) == nil)
        #expect(context.session.workingCopy?.pixelsPerMeter == 0)

        // The longest side is 400 units, 8 meters.
        #expect(await context.controller.generateRoom(
            entryId: fixture.room.id, kind: .kitchen, metersAcross: 8, seed: 3, usesWriter: false, editorModel: context.session
        ) == .generated)
        #expect(context.session.workingCopy?.pixelsPerMeter == 50)

        // Opening the sheet again does not ask for it.
        context.controller.beginGeneratingRoom(entryId: fixture.room.id, editorModel: context.session)
        #expect(context.session.roomGeneration.isPresented)
        #expect(!context.session.roomGeneration.needsScale)
        #expect(context.session.roomGeneration.kind == .kitchen, "the name of the room says what it is")
    }

    @Test("The scale of a map is saved with it")
    func scaleIsPersistent() throws {
        let map = MapModel(id: UUID(), name: "Scaled", pixelsPerMeter: 37.5)
        let copy = map.copy()
        #expect(copy.pixelsPerMeter == 37.5)
        let snapshot = MapSnapshot(map)
        #expect(snapshot.makeModel().pixelsPerMeter == 37.5)
        let data = try JSONEncoder().encode(map)
        #expect(try JSONDecoder().decode(MapModel.self, from: data).pixelsPerMeter == 37.5)
        let plain = try JSONEncoder().encode(MapModel(id: UUID(), name: "Plain"))
        #expect(try JSONDecoder().decode(MapModel.self, from: plain).pixelsPerMeter == 0)
    }
}
#endif

// @copyright André Trettin

#if (os(iOS) || os(macOS) || os(visionOS)) && canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import GameRPG
@testable import MapRPG

@MainActor
@Suite("Doors, lights and place names on the 3D table", .tags(.table3D))
struct GameTableFixtureTests {
    @Test("A door gets a touch volume that covers its leaf while it is open")
    func doorVolumes() throws {
        let closed = Self.map([Self.room(), Self.door(isOpen: false)])
        let open = Self.map([Self.room(), Self.door(isOpen: true)])

        let closedDoor = try #require(TableFixtures.doors(of: closed, visibility: Self.visibility(closed)).first)
        let openDoor = try #require(TableFixtures.doors(of: open, visibility: Self.visibility(open)).first)

        #expect(closedDoor.kind == .door(isOpen: false))
        #expect(closedDoor.outlines.count == 1)
        #expect(openDoor.kind == .door(isOpen: true))
        #expect(openDoor.outlines.count == 2)
        #expect(openDoor.top > 0)
    }

    @Test("A door in ground the players have not seen has no volume in their view")
    func hiddenDoor() {
        let map = Self.map([Self.room(isShown: false), Self.door(isOpen: false)])

        #expect(TableFixtures.doors(of: map, visibility: Self.visibility(map, isGameMaster: false)).isEmpty)
        #expect(TableFixtures.doors(of: map, visibility: Self.visibility(map)).count == 1)
    }

    @Test("Lights are switched in the flashlight mode: the game master all, a player those next to the own pin")
    func switchableLights() {
        let near = Self.candle(at: CGPoint(x: 100, y: 100))
        let far = Self.candle(at: CGPoint(x: 500, y: 300))
        let playerId = UUID()
        let pin = MapPinModel(id: playerId, name: "Player", location: CGPoint(x: 120, y: 100), isPlayer: true)
        let map = Self.map([Self.room(), near, far], pins: [pin])
        func switchable(_ viewer: MapLightViewer) -> [UUID] {
            map.switchableLights(for: viewer, entries: map.entries, pins: map.mapPins).map { $0.id }
        }

        #expect(switchable(.gameMaster).isEmpty)

        map.setFlashlight(true)

        #expect(switchable(.gameMaster) == [near.id, far.id])
        #expect(switchable(.player(pinId: playerId)) == [near.id])
        #expect(switchable(.party) == [near.id])
        #expect(switchable(.nobody).isEmpty)
    }

    @Test("The editor's table switches every light, in the flashlight mode or not")
    func editorLights() {
        let candle = Self.candle(at: CGPoint(x: 100, y: 100))
        let map = Self.map([Self.room(), candle])

        let lights = TableFixtures.lights(
            of: map, viewer: .gameMaster, isGameMaster: true, isEditor: true, visibility: Self.visibility(map)
        )

        #expect(lights.map(\.id) == [candle.id])
        #expect(TableFixtures.lights(
            of: map, viewer: .gameMaster, isGameMaster: true, isEditor: false, visibility: Self.visibility(map)
        ).isEmpty)
    }

    @Test("A landscape names its villages; the players only those they see")
    func callouts() throws {
        let village = MapEntryModel(id: UUID(), name: "2. Oakford", content: "", coordinates: Self.square(100, 100, 40), isShown: true)
        let fog = MapEntryModel(id: UUID(), name: "", content: "", coordinates: Self.square(100, 100, 120))
        let map = MapModel(id: UUID(), name: "Region", category: .landscape, entries: [village, fog], width: 600, height: 400)

        let master = TableCallouts.make(of: map, isGameMaster: true, canAct: true)

        #expect(master.map(\.title) == ["Oakford"])
        #expect(try #require(master.first).isHidden)
        #expect(TableCallouts.make(of: map, isGameMaster: false, canAct: false).isEmpty)
    }

    @Test("A floor plan gets no callouts")
    func floorPlanHasNoCallouts() {
        let map = Self.map([Self.room()])

        #expect(TableCallouts.make(of: map, isGameMaster: true, canAct: true).isEmpty)
    }

    @Test("In a Solo Game doors and rooms go to the story, and hidden rooms have no volume")
    func soloGameTapsFollowTheStory() async throws {
        let shown = Self.room()
        let hidden = MapEntryModel(id: UUID(), name: "Vault", content: "", coordinates: Self.square(400, 200, 100))
        let door = Self.door(isOpen: false)
        let (game, live) = try Self.makeTable([shown, hidden, door])
        var tapped: [UUID] = []
        game.solo = MapCoMasterActions(door: { tapped.append($0) }, room: { tapped.append($0) }, light: { tapped.append($0) })

        await game.toggleDoor(door.id)
        await game.toggleRoomVisibility(shown.id)
        game.syncPawnsWithMapPins()

        #expect(tapped == [door.id, shown.id])
        #expect(live.entries.first { $0.id == door.id }?.isShown == false, "the story decides, not the table")
        #expect(!game.showsMasterTools)
        #expect(game.setup.roomHitAreas.map(\.roomId) == [shown.id])
    }

    @Test("The game master's table stands volumes for doors and lights, and a tap on a light switches it")
    func gameMasterSwitchesALight() async throws {
        let candle = Self.candle(at: CGPoint(x: 100, y: 100))
        let door = Self.door(isOpen: false)
        let (game, live) = try Self.makeTable([Self.room(), door, candle])
        live.setFlashlight(true)

        game.syncPawnsWithMapPins()
        #expect(Set(game.setup.fixtureAreas.map(\.fixtureId)) == [door.id, candle.id])

        await game.lightTapped(candle.id)

        #expect(live.entries.first { $0.id == candle.id }?.isBurning == !candle.isBurning)
    }

    @Test("Doors and switchable lights get a button, which works like a tap on them")
    func fixtureButtons() async throws {
        let candle = Self.candle(at: CGPoint(x: 100, y: 100))
        let door = Self.door(isOpen: false)
        let (game, live) = try Self.makeTable([Self.room(), door, candle])

        // Out of the flashlight mode no light can be switched.
        game.syncPawnsWithMapPins()
        #expect(game.callouts.map(\.id) == [door.id])

        live.setFlashlight(true)
        game.syncPawnsWithMapPins()
        #expect(Set(game.callouts.map(\.id)) == [door.id, candle.id])
        #expect(Set(game.calloutPositions.keys) == [door.id, candle.id])

        await game.calloutTapped(candle.id)

        #expect(live.entries.first { $0.id == candle.id }?.isBurning == !candle.isBurning)
    }

    @Test("A light that only shows its flame gets no button")
    func unswitchableLightHasNoButton() {
        let candle = Self.candle(at: CGPoint(x: 100, y: 100), isBurning: true)
        let map = Self.map([Self.room(), candle])
        map.setFlashlight(true)
        let lights = TableFixtures.lights(
            of: map, viewer: .nobody, isGameMaster: true, isEditor: false, visibility: Self.visibility(map)
        )

        #expect(lights.count == 1)
        #expect(TableCallouts.buttons(for: lights).isEmpty)
    }

    // MARK: - Fixtures

    private static func makeTable(_ entries: [MapEntryModel]) throws -> (GameTableModel, MapModel) {
        let stored = MapModel(id: MapModel.previewId, name: "Table test map", entries: entries, width: 600, height: 400)
        let mapRoot = MapRootModel.previewFixture(models: [stored])
        let live = try #require(mapRoot.mapGameControllable.gameModel.itemData[stored.id] as? MapModel)
        let game = GameTableModel(mapRoot: mapRoot, photoRoot: mapRoot.photoRoot)
        game.currentMapId = stored.id
        game.isGameMaster = true
        return (game, live)
    }

    private static func map(_ entries: [MapEntryModel], pins: [MapPinModel] = []) -> MapModel {
        MapModel(id: UUID(), name: "House", entries: entries, width: 600, height: 400, mapPins: pins, pixelsPerMeter: 40)
    }

    private static func visibility(_ map: MapModel, isGameMaster: Bool = true) -> TableStructureVisibility {
        TableStructureVisibility(mapModel: map, isGameMaster: isGameMaster, viewers: nil)
    }

    private static func square(_ x: CGFloat, _ y: CGFloat, _ side: CGFloat) -> [CGPoint] {
        [
            CGPoint(x: x - side / 2, y: y - side / 2), CGPoint(x: x + side / 2, y: y - side / 2),
            CGPoint(x: x + side / 2, y: y + side / 2), CGPoint(x: x - side / 2, y: y + side / 2)
        ]
    }

    private static func room(isShown: Bool = true) -> MapEntryModel {
        MapEntryModel(id: UUID(), name: "Hall", content: "", coordinates: square(150, 150, 200), isShown: isShown)
    }

    /// A door in the right wall of the room.
    private static func door(isOpen: Bool) -> MapEntryModel {
        MapEntryModel(
            id: UUID(), name: "Door", content: "",
            coordinates: [CGPoint(x: 245, y: 130), CGPoint(x: 255, y: 130), CGPoint(x: 255, y: 170), CGPoint(x: 245, y: 170)],
            roomType: .door, isShown: isOpen
        )
    }

    private static func candle(at point: CGPoint, isBurning: Bool = false) -> MapEntryModel {
        MapEntryModel(
            id: UUID(), name: "Candle", content: "", coordinates: square(point.x, point.y, 8), roomType: .furniture,
            furnitureKind: .candle, isShown: isBurning
        )
    }
}

#endif

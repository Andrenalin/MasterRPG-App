// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
@testable import GameRPG
@testable import MapRPG

/// Co-Master game on a master's root: entering the place, doors that reveal the room behind them, and doors that stay shut while
/// a room next to them holds a living creature.
@Suite("Co-Master controller", .serialized)
@MainActor
struct CoMasterControllerTests {
    private static func rect(_ x: CGFloat, _ width: CGFloat, y: CGFloat = 0, _ height: CGFloat = 100) -> [CGPoint] {
        [CGPoint(x: x, y: y), CGPoint(x: x + width, y: y), CGPoint(x: x + width, y: y + height), CGPoint(x: x, y: y + height)]
    }

    @MainActor
    private struct Fixture {
        let root: GameRoot
        let model: CoMasterGameModel
        let mapId: UUID
        let roomIds: [UUID]
        let doorIds: [UUID]
        let monsterId: UUID

        var map: MapModel { root.mapRoot.mapGameControllable.liveMap(for: mapId) }

        func room(_ index: Int) -> MapEntryModel? { map.entries.first { $0.id == roomIds[index] } }

        /// Waits for the action the controller scheduled.
        func settle() async {
            _ = await awaitCondition(timeout: .seconds(20), pollInterval: .milliseconds(10)) { !model.isWorking }
        }
    }

    /// Three rooms in a row, A (nobody), B (a monster) and C (nobody), with a door between each two.
    private static func makeFixture() async throws -> Fixture {
        let root = try await MockRoot.createGameRoot()
        try await MockRoot.resetTestData(for: root.adventureRoot)
        try await MockRoot.resetGameController(for: root)
        let masterId = UUID()
        root.gameModel.reset(gameConfig: GameConfigModel(
            id: masterId, state: .started, master: MasterGameModel(id: masterId, type: .master, name: "Host")
        ))
        root.gameModel.masterController = MasterController(root: root, asProxy: false)
        try await MockRoot.importTestData(into: root.adventureRoot)
        root.adventureRoot.startGame()

        let rooms = [0, 100, 200].enumerated().map { index, x in
            MapEntryModel(id: UUID(), name: "Room \(index + 1)", content: "", coordinates: rect(CGFloat(x), 100))
        }
        let doors = [100, 200].map { x in
            MapEntryModel(id: UUID(), name: "", content: "", coordinates: rect(CGFloat(x) - 5, 10, y: 40, 20), roomType: .door)
        }
        let monster = MapPinModel(id: UUID(), name: "Goblin", characterId: UUID(), location: CGPoint(x: 150, y: 50), isShown: false)
        let map = MapModel(id: UUID(), name: "Cellar", entries: rooms + doors, mapPins: [monster])
        root.mapRoot.gameController.setGame(item: map, itemId: map.id)

        let story = CoMasterStory(
            title: "T", intro: "Intro", places: [CoMasterStory.Place(name: "Cellar", text: "Dark.", mapIds: [map.id])], ending: "End"
        )
        let model = CoMasterGameModel(story: story, adventureId: UUID())
        model.progress = CoMasterDirector.apply(.beginAdventure, to: model.progress, placeCount: 1)
        root.gameModel.coMaster = model
        return Fixture(root: root, model: model, mapId: map.id, roomIds: rooms.map(\.id), doorIds: doors.map(\.id), monsterId: monster.id)
    }

    @Test("Entering the place shows its first room and puts the party in it")
    func enterPlace() async throws {
        let fixture = try await Self.makeFixture()
        fixture.root.coMasterController.perform(.enterPlace)
        await fixture.settle()
        #expect(fixture.model.progress.placeEntered)
        #expect(fixture.model.partyRoomId == fixture.roomIds[0])
        #expect(fixture.room(0)?.isShown == true)
        #expect(fixture.room(1)?.isShown == false)
        #expect(fixture.room(0)?.focused == true)
    }

    @Test("A door shows the room behind it and its creatures, and the party steps in")
    func openDoor() async throws {
        let fixture = try await Self.makeFixture()
        fixture.root.coMasterController.perform(.enterPlace)
        await fixture.settle()

        fixture.root.coMasterController.tapDoor(fixture.doorIds[0])
        await fixture.settle()

        #expect(fixture.room(1)?.isShown == true)
        #expect(fixture.room(2)?.isShown == false)
        #expect(fixture.model.partyRoomId == fixture.roomIds[1])
        #expect(fixture.map.mapPins.first { $0.id == fixture.monsterId }?.isShown == true, "the monster shows with its room")
        #expect(fixture.map.entries.first { $0.id == fixture.doorIds[0] }?.isShown == true, "the door is open")
        #expect(fixture.root.coMasterController.order(of: fixture.model) == .startBattle(foes: ["Goblin"]))
    }

    @Test("The door out of a room with a living creature stays shut until it is dead")
    func lockedUntilDead() async throws {
        let fixture = try await Self.makeFixture()
        fixture.root.coMasterController.perform(.enterPlace)
        await fixture.settle()
        fixture.root.coMasterController.tapDoor(fixture.doorIds[0])
        await fixture.settle()

        fixture.root.coMasterController.tapDoor(fixture.doorIds[1])
        await fixture.settle()
        #expect(fixture.room(2)?.isShown == false)
        #expect(fixture.model.notice == .lockedByFoes(roomName: "Room 2"))

        _ = fixture.root.mapRoot.mapGameControllable.toggleDeadPin(itemId: fixture.mapId, pinId: fixture.monsterId)
        fixture.root.coMasterController.tapDoor(fixture.doorIds[1])
        await fixture.settle()
        #expect(fixture.room(2)?.isShown == true)
        #expect(fixture.model.partyRoomId == fixture.roomIds[2])
        #expect(fixture.model.notice == nil)
        #expect(fixture.root.coMasterController.order(of: fixture.model) == .placeCleared(isLast: true))
    }

    @Test("A door that is not in the party's room does nothing")
    func farDoor() async throws {
        let fixture = try await Self.makeFixture()
        fixture.root.coMasterController.perform(.enterPlace)
        await fixture.settle()
        fixture.root.coMasterController.tapDoor(fixture.doorIds[1])
        await fixture.settle()
        #expect(fixture.model.notice == .doorNotNextToParty)
        #expect(fixture.room(1)?.isShown == false)
        #expect(fixture.room(2)?.isShown == false)
    }

    /// Two floors: the first room of the ground floor is a staircase that links to the first room of the cellar.
    private static func makeTwoFloors(guarded: Bool) async throws -> (fixture: Fixture, cellarMapId: UUID, cellarRoomId: UUID) {
        let fixture = try await makeFixture()
        let cellarRoom = MapEntryModel(id: UUID(), name: "Cellar stairs", content: "", coordinates: rect(0, 100))
        let cellar = MapModel(id: UUID(), name: "Cellar", entries: [cellarRoom])
        fixture.root.mapRoot.gameController.setGame(item: cellar, itemId: cellar.id)
        let link = LinkBuilder.markdown(name: "Down", module: .map, itemId: cellar.id, entryId: cellarRoom.id)
        let ground = fixture.map
        var entries = ground.entries
        entries[0].content = "Stairs down. \(link)"
        ground.entries = entries
        if guarded {
            var pins = ground.mapPins
            pins.append(MapPinModel(id: UUID(), name: "Rat", characterId: UUID(), location: CGPoint(x: 20, y: 20), isShown: false))
            ground.mapPins = pins
        }
        let story = CoMasterStory(
            title: "T", intro: "", places: [CoMasterStory.Place(name: "Cellar", text: "", mapIds: [ground.id, cellar.id])], ending: ""
        )
        let model = CoMasterGameModel(story: story, adventureId: UUID())
        model.progress = CoMasterDirector.apply(.beginAdventure, to: model.progress, placeCount: 1)
        fixture.root.gameModel.coMaster = model
        return (Fixture(root: fixture.root, model: model, mapId: ground.id, roomIds: fixture.roomIds, doorIds: fixture.doorIds, monsterId: fixture.monsterId), cellar.id, cellarRoom.id)
    }

    @Test("The staircase the party stands in loads the next floor and puts the party on its stairs")
    func stairs() async throws {
        let (fixture, cellarId, cellarRoomId) = try await Self.makeTwoFloors(guarded: false)
        fixture.root.coMasterController.perform(.enterPlace)
        await fixture.settle()
        fixture.root.coMasterController.tapRoom(fixture.roomIds[0])
        await fixture.settle()
        #expect(fixture.model.partyMapId == cellarId)
        #expect(fixture.model.partyRoomId == cellarRoomId)
        let cellar = fixture.root.mapRoot.mapGameControllable.liveMap(for: cellarId)
        #expect(cellar.entries.first { $0.id == cellarRoomId }?.isShown == true)
    }

    @Test("Stairs with a living creature in them stay unused; a room that is no staircase is no way down")
    func stairsLocked() async throws {
        let (fixture, _, _) = try await Self.makeTwoFloors(guarded: true)
        fixture.root.coMasterController.perform(.enterPlace)
        await fixture.settle()
        // The rat shows with the room and holds the party in it.
        fixture.root.coMasterController.tapRoom(fixture.roomIds[0])
        await fixture.settle()
        #expect(fixture.model.notice == .lockedByFoes(roomName: "Room 1"))
        #expect(fixture.model.partyMapId == fixture.mapId)

        fixture.root.coMasterController.tapRoom(fixture.roomIds[1])
        await fixture.settle()
        #expect(fixture.model.partyRoomId == fixture.roomIds[0], "only the room the party stands in can be tapped")
    }
}
#endif

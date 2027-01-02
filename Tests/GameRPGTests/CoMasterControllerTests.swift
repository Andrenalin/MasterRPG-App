// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
@testable import GameRPG
@testable import MapRPG
@testable import TableRPG

/// Co-Master game on a master's root: entering the map of a step, the choices of the panel, doors that reveal the room behind them, and doors that stay shut while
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
        let placeId: UUID
        let endId: UUID
        /// Records what the host sends to the players.
        let network: MasterNetworkControllableMock

        var map: MapModel { root.mapRoot.mapGameControllable.liveMap(for: mapId) }

        func room(_ index: Int) -> MapEntryModel? { map.entries.first { $0.id == roomIds[index] } }

        /// Waits for the action the controller scheduled.
        func settle() async {
            #expect(await awaitCondition(timeout: .seconds(20), pollInterval: .milliseconds(10)) { !model.isWorking })
        }

        var sent: [GameNetworkModel] { network.sendResponseHistory.compactMap { $0 as? GameNetworkModel } }

        /// The map as the players got it last: its open rooms, doors and lights, and the pins they see. A map state message is
        /// `id:isShown:focused|` for every entry, then the pointer and the visible pins as JSON.
        func playersSee(_ id: UUID? = nil) throws -> (shown: Set<UUID>, pins: Set<UUID>) {
            let message = try #require(sent.last { $0.subType == .mapState && $0.data.id == id ?? mapId }, "no map state was sent")
            let text = String(decoding: try #require(message.data.data), as: UTF8.self)
            let json = try #require(text.firstIndex(of: "["))
            let shown = text[..<json].split(separator: "|").map { $0.split(separator: ":") }.filter { $0.dropFirst().first == "true" }
            let values = try #require(try JSONSerialization.jsonObject(with: Data(text[json...].utf8)) as? [Any])
            let pins = values.dropFirst().compactMap { ($0 as? [String: Any])?["id"] as? String }
            return (Set(shown.compactMap { $0.first.flatMap { UUID(uuidString: String($0)) } }), Set(pins.compactMap { UUID(uuidString: $0) }))
        }
    }

    /// A start that leads to the step the tests play in (a place on `mapIds`, with a choice and a way out) and an ending. The model
    /// stands in the place.
    private static func makeModel(mapIds: [UUID]) throws -> (model: CoMasterGameModel, placeId: UUID, endId: UUID) {
        let adventureId = UUID(), startId = UUID(), placeId = UUID(), endId = UUID()
        func link(_ name: String, to id: UUID) -> String {
            LinkBuilder.markdown(name: name, module: .adventure, itemId: adventureId, entryId: id)
        }
        let maps = mapIds.map { LinkBuilder.markdown(name: "Map", module: .map, itemId: $0) }
        let entries = [
            AdventureEntryModel(id: startId, name: "Start", content: "Intro\n→ \(link("Down", to: placeId))"),
            AdventureEntryModel(
                id: placeId, name: "Cellar", content: "Dark.\n\(maps.joined(separator: "\n"))\n→ \(link("Climb out", to: endId))\n↩ \(link("Run", to: endId))"
            ),
            AdventureEntryModel(id: endId, name: "Outside", content: "Fresh air.")
        ]
        let tree = try #require(CoMasterTree(title: "T", entries: entries))
        let model = CoMasterGameModel(tree: tree, adventureId: adventureId)
        model.moveTo(placeId)
        return (model, placeId, endId)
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
        let network = MasterNetworkControllableMock()
        root.networkStore = GameNetworkController(name: "Host", proxy: false, masterBuilder: { _, _ in network }, playerBuilder: { _, _ in PlayerStoreAbstractionMock() })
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

        let (model, placeId, endId) = try makeModel(mapIds: [map.id])
        root.gameModel.coMaster = model
        return Fixture(root: root, model: model, mapId: map.id, roomIds: rooms.map(\.id), doorIds: doors.map(\.id), monsterId: monster.id, placeId: placeId, endId: endId, network: network)
    }

    @Test("Entering the place shows its first room and puts the party in it")
    func enterPlace() async throws {
        let fixture = try await Self.makeFixture()
        fixture.root.coMasterController.perform(.enterMap)
        await fixture.settle()
        #expect(fixture.model.mapIsEntered)
        #expect(fixture.model.partyRoomId == fixture.roomIds[0])
        #expect(fixture.room(0)?.isShown == true)
        #expect(fixture.room(1)?.isShown == false)
        #expect(fixture.room(0)?.focused == true)
    }

    @Test("A door shows the room behind it and its creatures, and the party steps in")
    func openDoor() async throws {
        let fixture = try await Self.makeFixture()
        fixture.root.coMasterController.perform(.enterMap)
        await fixture.settle()

        fixture.root.coMasterController.tapDoor(fixture.doorIds[0])
        await fixture.settle()

        #expect(fixture.room(1)?.isShown == true)
        #expect(fixture.room(2)?.isShown == false)
        #expect(fixture.model.partyRoomId == fixture.roomIds[1])
        #expect(fixture.map.mapPins.first { $0.id == fixture.monsterId }?.isShown == true, "the monster shows with its room")
        #expect(fixture.map.entries.first { $0.id == fixture.doorIds[0] }?.isShown == true, "the door is open")
        #expect(fixture.root.coMasterController.phase(of: fixture.model) == .foes(["Goblin"]))
    }

    @Test("The door out of a room with a living creature stays shut until it is dead")
    func lockedUntilDead() async throws {
        let fixture = try await Self.makeFixture()
        fixture.root.coMasterController.perform(.enterMap)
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
        #expect(fixture.root.coMasterController.phase(of: fixture.model) == .exploring)
    }

    @Test("A door that is not in the party's room does nothing")
    func farDoor() async throws {
        let fixture = try await Self.makeFixture()
        fixture.root.coMasterController.perform(.enterMap)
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
        let (model, placeId, endId) = try makeModel(mapIds: [ground.id, cellar.id])
        fixture.root.gameModel.coMaster = model
        return (Fixture(root: fixture.root, model: model, mapId: ground.id, roomIds: fixture.roomIds, doorIds: fixture.doorIds, monsterId: fixture.monsterId, placeId: placeId, endId: endId, network: fixture.network), cellar.id, cellarRoom.id)
    }

    @Test("The staircase the party stands in loads the next floor and puts the party on its stairs")
    func stairs() async throws {
        let (fixture, cellarId, cellarRoomId) = try await Self.makeTwoFloors(guarded: false)
        fixture.root.coMasterController.perform(.enterMap)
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
        fixture.root.coMasterController.perform(.enterMap)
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

    @Test("A fight leaves the way out the story gives; taking it goes on to the next step and ends with Finish")
    func retreatAndFinish() async throws {
        let fixture = try await Self.makeFixture()
        fixture.root.coMasterController.perform(.enterMap)
        await fixture.settle()
        fixture.root.coMasterController.tapDoor(fixture.doorIds[0])
        await fixture.settle()

        let choices = fixture.root.coMasterController.choices(of: fixture.model)
        #expect(choices.first == .startBattle)
        let retreat = try #require(choices.dropFirst().first)
        #expect(choices.count == 2)

        fixture.root.coMasterController.perform(retreat)
        await fixture.settle()
        #expect(fixture.model.node.id == fixture.endId)
        #expect(!fixture.model.mapIsEntered)
        #expect(fixture.model.partyRoomId != nil, "where the party stands is kept for a step on the same Map")
        #expect(fixture.root.coMasterController.partyRoom(of: fixture.model) == nil)
        #expect(fixture.root.coMasterController.choices(of: fixture.model) == [.finish])

        fixture.root.coMasterController.perform(.finish)
        await fixture.settle()
        #expect(fixture.model.isFinished)
        #expect(fixture.root.coMasterController.choices(of: fixture.model).isEmpty)
    }

    @Test("The rooms behind the doors of the party's room are choices; taking one steps in")
    func roomChoices() async throws {
        let fixture = try await Self.makeFixture()
        #expect(fixture.root.coMasterController.choices(of: fixture.model) == [.enterMap])
        fixture.root.coMasterController.perform(.enterMap)
        await fixture.settle()

        let choices = fixture.root.coMasterController.choices(of: fixture.model)
        let exit = CoMasterRoomExit(doorId: fixture.doorIds[0], roomName: "Room 2")
        #expect(choices.first == .room(exit))
        #expect(choices.contains { if case .option(let option) = $0 { option.kind == .go } else { false } })
        #expect(!choices.contains { if case .option(let option) = $0 { option.kind == .retreat } else { false } }, "no way out of a fight without a fight")

        fixture.root.coMasterController.perform(.room(exit))
        await fixture.settle()
        #expect(fixture.model.partyRoomId == fixture.roomIds[1])
    }

    @Test("A free room offers its search, its risk and the listening at doors to rooms not opened; each is done once and shown in the story")
    func roomActions() async throws {
        let fixture = try await Self.makeFixture()
        var entries = fixture.map.entries
        entries[0].content = "A low hall.\n\n🔍 A coin lies in the dust.\n🎲 Pick the lock | The lock clicks open. | The pick breaks."
        entries[1].content = "A damp cell.\n\n💀 A rusted key hangs from a belt.\n👂 Something growls and scratches."
        fixture.map.entries = entries

        let controller = fixture.root.coMasterController
        controller.perform(.enterMap)
        await fixture.settle()

        func actions() -> [CoMasterRoomAction] { controller.situation(of: fixture.model).roomActions }
        let listen = CoMasterRoomAction.listen(doorId: fixture.doorIds[0], roomName: "Room 2")
        #expect(actions() == [.search, .gamble(label: "Pick the lock"), listen])
        let choices = controller.choices(of: fixture.model)
        #expect(choices.prefix(3) == [.act(.search), .act(.gamble(label: "Pick the lock")), .act(listen)])

        // Taking the risk leaves nothing but its roll, and holds the party until it is made.
        controller.perform(.act(.gamble(label: "Pick the lock")))
        await fixture.settle()
        #expect(controller.choices(of: fixture.model) == [
            .risk(label: "Pick the lock", isSuccess: true), .risk(label: "Pick the lock", isSuccess: false)
        ])
        controller.tapDoor(fixture.doorIds[0])
        await fixture.settle()
        #expect(fixture.model.notice == .rollFirst)
        #expect(fixture.model.partyRoomId == fixture.roomIds[0])

        controller.perform(.search, in: fixture.model)
        controller.perform(.search, in: fixture.model)
        controller.perform(.gamble(label: "Pick the lock"), isSuccess: true, in: fixture.model)
        controller.perform(listen, in: fixture.model)
        let found = fixture.model.discoveries[fixture.roomIds[0]] ?? []
        #expect(found.map(\.text).count == 3, "a search is done once")
        #expect(found[0].text == "A coin lies in the dust.")
        #expect(found[1].heading == "Pick the lock")
        #expect(found[1].text == "The lock clicks open.", "the host said it worked")
        #expect(found[2].text == "Something growls and scratches.")
        #expect(actions().isEmpty)

        // A failed roll shows the other text and is done as well.
        let failed = try await Self.makeFixture()
        var again = failed.map.entries
        again[0].content = "Hall.\n\n🎲 Climb | Up you go. | You slip."
        failed.map.entries = again
        failed.root.coMasterController.perform(.enterMap)
        await failed.settle()
        failed.root.coMasterController.perform(.gamble(label: "Climb"), isSuccess: false, in: failed.model)
        #expect(failed.model.discoveries[failed.roomIds[0]]?.first?.text == "You slip.")
    }

    @Test("The bodies are offered after the fight, not while creatures hold the room; the door of an opened room is not listened at")
    func bodiesAfterTheFight() async throws {
        let fixture = try await Self.makeFixture()
        var entries = fixture.map.entries
        entries[1].content = "A damp cell.\n\n💀 A rusted key hangs from a belt.\n👂 Growling."
        fixture.map.entries = entries
        let controller = fixture.root.coMasterController
        controller.perform(.enterMap)
        await fixture.settle()
        controller.tapDoor(fixture.doorIds[0])
        await fixture.settle()
        #expect(controller.situation(of: fixture.model).roomActions.isEmpty, "the goblin is alive")

        let index = try #require(fixture.map.mapPins.firstIndex { $0.id == fixture.monsterId })
        fixture.map.mapPins[index].isDead = true
        let situation = controller.situation(of: fixture.model)
        #expect(situation.foesInPartyRoom.isEmpty)
        #expect(situation.roomActions == [.bodies])
        controller.perform(.bodies, in: fixture.model)
        #expect(controller.situation(of: fixture.model).roomActions.isEmpty)
        #expect(fixture.model.discoveries[fixture.roomIds[1]]?.first?.text == "A rusted key hangs from a belt.")
    }

    /// The party steps into Room 2, where the goblin sleeps.
    private static func enterSleepers() async throws -> Fixture {
        let fixture = try await makeFixture()
        var entries = fixture.map.entries
        entries[1].content = "A dormitory.\n\n🔍 A coin.\n💀 A key.\n💤 Stealth: hard | It snores on. | It wakes."
        fixture.map.entries = entries
        fixture.root.coMasterController.perform(.enterMap)
        await fixture.settle()
        fixture.root.coMasterController.tapDoor(fixture.doorIds[0])
        await fixture.settle()
        return fixture
    }

    @Test("Sleepers are rolled past: they hold nothing and the way on is open")
    func sneakPast() async throws {
        let fixture = try await Self.enterSleepers()
        let controller = fixture.root.coMasterController
        #expect(controller.phase(of: fixture.model) == .sleepers(["Goblin"]))
        #expect(controller.choices(of: fixture.model) == [
            .sneak(title: "Stealth: hard", isSuccess: true), .sneak(title: "Stealth: hard", isSuccess: false)
        ])

        controller.perform(.sneak(title: "Stealth: hard", isSuccess: true))
        await fixture.settle()

        #expect(controller.phase(of: fixture.model) == .exploring)
        #expect(controller.situation(of: fixture.model).roomActions == [.search], "no bodies to search: it is alive")
        #expect(fixture.model.discoveries[fixture.roomIds[1]]?.first?.text == "It snores on.")
        controller.tapDoor(fixture.doorIds[1])
        await fixture.settle()
        #expect(fixture.model.partyRoomId == fixture.roomIds[2])
    }

    @Test("A failed roll wakes the sleepers: they have to be fought")
    func wakeSleepers() async throws {
        let fixture = try await Self.enterSleepers()
        let controller = fixture.root.coMasterController

        controller.perform(.sneak(title: "Stealth: hard", isSuccess: false))
        await fixture.settle()

        #expect(controller.phase(of: fixture.model) == .foes(["Goblin"]))
        #expect(controller.choices(of: fixture.model).first == .startBattle)
        #expect(fixture.model.discoveries[fixture.roomIds[1]]?.first?.text == "It wakes.")
        controller.tapDoor(fixture.doorIds[1])
        await fixture.settle()
        #expect(fixture.model.notice == .lockedByFoes(roomName: "Room 2"))
    }

    @Test("A step on the Map the party stands on goes on there: a conversation and back, and a walk to a named room")
    func stepsOnTheSameMap() async throws {
        let fixture = try await Self.makeFixture()
        let controller = fixture.root.coMasterController
        controller.perform(.enterMap)
        await fixture.settle()
        let talkId = UUID(), walkId = UUID(), mapId = fixture.mapId
        let story = UUID()
        let link = { (name: String, id: UUID) in LinkBuilder.markdown(name: name, module: .adventure, itemId: story, entryId: id) }
        let map = LinkBuilder.markdown(name: "Map", module: .map, itemId: mapId)
        let target = LinkBuilder.markdown(name: "Room 3", module: .map, itemId: mapId, entryId: fixture.roomIds[2])
        let startId = UUID(), backId = UUID()
        let tree = try #require(CoMasterTree(title: "T", entries: [
            AdventureEntryModel(id: startId, name: "Square", content: "\(map)\n❓ \(link("Talk", talkId))"),
            AdventureEntryModel(id: talkId, name: "Talk", content: "He nods.\n→ \(link("Go on", backId))"),
            AdventureEntryModel(id: backId, name: "Again", content: "\(map)\n→ \(link("Walk", walkId))"),
            AdventureEntryModel(id: walkId, name: "Walk", content: target)
        ]))
        let model = CoMasterGameModel(tree: tree, adventureId: story)
        fixture.root.gameModel.coMaster = model
        model.partyMapId = mapId
        model.partyRoomId = fixture.roomIds[0]
        model.mapIsEntered = true

        // The fixture's `settle` waits for its own model.
        func play(_ choice: CoMasterChoice) async {
            controller.perform(choice)
            #expect(await awaitCondition { !model.isWorking })
        }
        await play(.option(tree.start.options[0]))
        #expect(!model.mapIsEntered, "a conversation has no Map")
        await play(try #require(controller.choices(of: model).first))
        #expect(model.mapIsEntered, "back on the same Map nothing is entered anew")
        #expect(model.partyRoomId == fixture.roomIds[0])
        await play(try #require(controller.choices(of: model).last))
        #expect(model.partyRoomId == fixture.roomIds[2])
        #expect(model.visitedIds == [startId, talkId, backId, walkId])
    }

    @Test("What a choice opens reaches the players: rooms, doors and the creatures in them, never what is still closed")
    func playersGetWhatOpens() async throws {
        let fixture = try await Self.makeFixture()
        let rooms = fixture.roomIds, doors = fixture.doorIds

        fixture.root.coMasterController.perform(.enterMap)
        await fixture.settle()
        #expect(fixture.sent.contains { $0.data.id == fixture.mapId && $0.data.type == .map }, "the map is shown")
        var seen = try fixture.playersSee()
        #expect(seen.shown == [rooms[0]])
        #expect(seen.pins.isEmpty)

        fixture.root.coMasterController.tapDoor(doors[0])
        await fixture.settle()
        seen = try fixture.playersSee()
        #expect(seen.shown == [rooms[0], rooms[1], doors[0]])
        #expect(seen.pins == [fixture.monsterId])
    }

    @Test("The taps of the host's map are the choices: a door, a room with stairs and a light")
    func mapTaps() async throws {
        let (fixture, cellarId, cellarRoomId) = try await Self.makeTwoFloors(guarded: false)
        let actions = fixture.root.coMasterController.mapActions
        fixture.root.coMasterController.perform(.enterMap)
        await fixture.settle()

        let torch = MapEntryModel(id: UUID(), name: "Torch", content: "", coordinates: Self.rect(20, 10, y: 20, 10), roomType: .furniture, furnitureKind: .candle)
        var entries = fixture.map.entries
        entries.append(torch)
        fixture.map.entries = entries

        actions.light(torch.id)
        await fixture.settle()
        #expect(fixture.map.entries.first { $0.id == torch.id }?.isBurning == true)
        #expect(try fixture.playersSee().shown.contains(torch.id), "the players see it lit")
        actions.light(torch.id)
        await fixture.settle()
        #expect(try !fixture.playersSee().shown.contains(torch.id))

        // Something that is no light changes nothing and sends nothing.
        let count = fixture.sent.count
        actions.light(fixture.roomIds[1])
        await fixture.settle()
        #expect(fixture.sent.count == count)

        actions.door(fixture.doorIds[0])
        await fixture.settle()
        #expect(try fixture.playersSee().shown.contains(fixture.doorIds[0]))

        // With the goblin dead, back through the open door to the stairs, and down.
        _ = fixture.root.mapRoot.mapGameControllable.toggleDeadPin(itemId: fixture.mapId, pinId: fixture.monsterId)
        actions.door(fixture.doorIds[0])
        await fixture.settle()
        #expect(fixture.model.partyRoomId == fixture.roomIds[0])
        actions.room(fixture.roomIds[0])
        await fixture.settle()
        #expect(fixture.model.partyMapId == cellarId)
        #expect(try fixture.playersSee(cellarId).shown == [cellarRoomId])
    }

    @Test("A refused action says why, changes nothing and sends nothing")
    func refusals() async throws {
        let fixture = try await Self.makeFixture()
        let controller = fixture.root.coMasterController
        // A door at the outer wall of the first room, with nothing behind it.
        let blind = MapEntryModel(id: UUID(), name: "", content: "", coordinates: Self.rect(-5, 10, y: 40, 20), roomType: .door)
        var entries = fixture.map.entries
        entries.append(blind)
        fixture.map.entries = entries

        controller.perform(.startBattle)
        await fixture.settle()
        #expect(fixture.model.notice == .battleNotStarted, "no map is shown yet")

        controller.perform(.enterMap)
        await fixture.settle()

        func refused(_ notice: CoMasterNotice, _ action: () -> Void) async {
            let sent = fixture.sent.count
            let party = fixture.model.partyRoomId
            let shown = fixture.map.entries.filter(\.isShown).map(\.id)
            action()
            await fixture.settle()
            #expect(fixture.model.notice == notice)
            #expect(fixture.sent.count == sent, "\(notice) sends nothing")
            #expect(fixture.model.partyRoomId == party)
            #expect(fixture.map.entries.filter(\.isShown).map(\.id) == shown)
        }

        await refused(.doorNotNextToParty) { controller.tapDoor(fixture.doorIds[1]) }
        await refused(.nothingBehind) { controller.tapDoor(blind.id) }
        await refused(.noStairs) { controller.tapRoom(fixture.roomIds[0]) }

        controller.tapDoor(fixture.doorIds[0])
        await fixture.settle()
        await refused(.lockedByFoes(roomName: "Room 2")) { controller.tapDoor(fixture.doorIds[1]) }

        controller.perform(.startBattle)
        await fixture.settle()
        #expect(fixture.root.mapRoot.mapGameControllable.battleRoundModel.isRunning)
        await refused(.battleRunning) { controller.tapDoor(fixture.doorIds[1]) }

        controller.perform(.endBattle)
        await fixture.settle()
        #expect(!fixture.root.mapRoot.mapGameControllable.battleRoundModel.isRunning)
    }

    @Test("A room behind an archway is a choice; a living creature holds the party as it does at a door")
    func archway() async throws {
        let fixture = try await Self.makeFixture()
        let map = fixture.map
        // No doors: a wall with a gap between the first two rooms, a whole one between the second and the third.
        let walls = [
            Self.rect(96, 8, y: 0, 20), Self.rect(96, 8, y: 80, 20), Self.rect(196, 8, y: 0, 100)
        ].map { MapEntryModel(id: UUID(), name: "", content: "", coordinates: $0, roomType: .wall) }
        map.entries = map.entries.filter(\.isRoom) + walls
        map.pixelsPerMeter = 40

        let controller = fixture.root.coMasterController
        controller.perform(.enterMap)
        await fixture.settle()
        let there = CoMasterRoomExit(archwayTo: fixture.roomIds[1], roomName: "Room 2")
        #expect(controller.situation(of: fixture.model).exits == [there])

        controller.perform(.room(there))
        await fixture.settle()
        #expect(fixture.model.partyRoomId == fixture.roomIds[1])
        #expect(fixture.room(1)?.isShown == true)
        #expect(fixture.room(2)?.isShown == false)
        #expect(fixture.map.mapPins.first { $0.id == fixture.monsterId }?.isShown == true)
        #expect(controller.situation(of: fixture.model).exits.isEmpty, "the goblin is in the way")

        let back = CoMasterRoomExit(archwayTo: fixture.roomIds[0], roomName: "Room 1")
        controller.perform(.room(back))
        await fixture.settle()
        #expect(fixture.model.notice == .lockedByFoes(roomName: "Room 2"))
        #expect(fixture.model.partyRoomId == fixture.roomIds[1])

        _ = fixture.root.mapRoot.mapGameControllable.toggleDeadPin(itemId: fixture.mapId, pinId: fixture.monsterId)
        #expect(controller.situation(of: fixture.model).exits == [back])
        controller.perform(.room(back))
        await fixture.settle()
        #expect(fixture.model.partyRoomId == fixture.roomIds[0])
    }

    @Test("Stairs are not used while a battle runs")
    func stairsInBattle() async throws {
        let (fixture, _, _) = try await Self.makeTwoFloors(guarded: true)
        fixture.root.coMasterController.perform(.enterMap)
        await fixture.settle()
        // In the app the host's own player view makes the shown map current; this game has none.
        try #require(await fixture.root.mapRoot.gameControllable.setCurrent(itemId: fixture.mapId))
        fixture.root.coMasterController.perform(.startBattle)
        await fixture.settle()
        try #require(fixture.root.mapRoot.mapGameControllable.battleRoundModel.isRunning)

        let sent = fixture.sent.count
        fixture.root.coMasterController.tapRoom(fixture.roomIds[0])
        await fixture.settle()
        #expect(fixture.model.notice == .battleRunning)
        #expect(fixture.model.partyMapId == fixture.mapId)
        #expect(fixture.sent.count == sent)
    }

    @Test("A place whose Map has no room is reported missing")
    func mapWithoutRooms() async throws {
        let fixture = try await Self.makeFixture()
        fixture.map.entries = []
        fixture.root.coMasterController.perform(.enterMap)
        await fixture.settle()
        #expect(fixture.model.notice == .mapMissing)
        #expect(fixture.model.isMapMissing)
        #expect(!fixture.model.mapIsEntered)
    }

    @Test("While an action runs, further choices and taps are ignored")
    func busy() async throws {
        let fixture = try await Self.makeFixture()
        let controller = fixture.root.coMasterController
        controller.perform(.enterMap)
        // The first action is only scheduled; everything until it ran is dropped.
        controller.tapDoor(fixture.doorIds[0])
        controller.tapRoom(fixture.roomIds[0])
        controller.perform(.finish)
        await fixture.settle()
        #expect(fixture.model.partyRoomId == fixture.roomIds[0])
        #expect(fixture.room(1)?.isShown == false)
        #expect(fixture.model.notice == nil)
        #expect(!fixture.model.isFinished)
    }

    @Test("Rolling a Table of the story shows it to the players")
    func showTable() async throws {
        let fixture = try await Self.makeFixture()
        let root = fixture.root
        let tableId = await root.tableRoot.itemController.addNew(type: .item)
        root.tableRoot.editController.reset(name: "Loot", itemId: tableId, forceSave: false)

        root.coMasterController.showTable(tableId)

        #expect(await awaitCondition { fixture.sent.contains { $0.data.id == tableId && $0.data.type == .table } })
    }

    @Test("The room the party stands in is read from the live map, with its description")
    func partyRoomDescription() async throws {
        let fixture = try await Self.makeFixture()
        #expect(fixture.root.coMasterController.partyRoom(of: fixture.model) == nil, "before the map is entered")

        let ground = fixture.map
        var entries = ground.entries
        entries[0].content = "A low hall."
        entries[1].content = "A damp cell."
        ground.entries = entries

        fixture.root.coMasterController.perform(.enterMap)
        await fixture.settle()
        #expect(fixture.root.coMasterController.partyRoom(of: fixture.model)?.content == "A low hall.")

        fixture.root.coMasterController.tapDoor(fixture.doorIds[0])
        await fixture.settle()
        let room = fixture.root.coMasterController.partyRoom(of: fixture.model)
        #expect(room?.name == "Room 2")
        #expect(room?.content == "A damp cell.")
    }
}

/// The words around a Solo Game's story follow the language the story is written in.
@Suite("Co-Master story language")
@MainActor
struct CoMasterStoryLanguageTests {
    private static let german = "Die Gruppe erreicht ein Dorf, in dem die Toten nicht begraben bleiben wollen. Eine alte Frau beobachtet sie vom Brunnen aus und flüstert von einem gebrochenen Versprechen. Der Wirt schweigt, doch seine Hände zittern, wenn er von der Nacht spricht."
    private static let english = "The party arrives in a town where the dead refuse to stay buried. An old woman watches them from the well and whispers of a promise broken long ago. The innkeeper says nothing, but his hands shake when he speaks of the night."

    @Test("The words follow the language of the story when the app has them")
    func detectsSupportedLanguage() {
        let fallback = Locale(identifier: "en")
        let supported = ["en", "de"]
        #expect(CoMasterStoryLanguage.locale(ofText: Self.german, supported: supported, fallback: fallback).identifier == "de")
        #expect(CoMasterStoryLanguage.locale(ofText: Self.english, supported: supported, fallback: Locale(identifier: "de")).identifier == "en")
    }

    @Test("A language the app has no words for, no text and an unclear text keep the app's language")
    func fallsBack() {
        let fallback = Locale(identifier: "fr")
        #expect(CoMasterStoryLanguage.locale(ofText: Self.german, supported: ["en"], fallback: fallback) == fallback)
        #expect(CoMasterStoryLanguage.locale(ofText: "", supported: ["en", "de"], fallback: fallback) == fallback)
        #expect(CoMasterStoryLanguage.locale(ofText: "12 3", supported: ["en", "de"], fallback: fallback) == fallback)
    }

    @Test("A room is read out by its description, not by the notes after it")
    func roomDescription() {
        let content = "A bustling space.\n\nInventory: cards, a tankard\n\nCeiling height: 3.4 m.\n\nExits\nNorth: 2. Staircase"
        #expect(CoMasterPanelText.description(ofRoomContent: content) == "A bustling space.")
        #expect(CoMasterPanelText.description(ofRoomContent: "  \n\nOnly this\n\nand that") == "Only this")
        #expect(CoMasterPanelText.description(ofRoomContent: "") == "")
    }

    @Test("The panel's buttons are written in the story's language")
    func panelTextFollowsLocale() {
        let exit = CoMasterRoomExit(doorId: UUID(), roomName: "3. Stable")
        let german = CoMasterPanelText.title(of: .room(exit), locale: Locale(identifier: "de"))
        let english = CoMasterPanelText.title(of: .room(exit), locale: Locale(identifier: "en"))
        #expect(english == "Go to 3. Stable")
        #expect(german == "Gehe zu 3. Stable")
        #expect(CoMasterPanelText.title(of: .startBattle, locale: Locale(identifier: "de")) != "Start Battle")
        #expect(CoMasterPanelText.restartTitle(locale: Locale(identifier: "en")) == "Restart")
        #expect(CoMasterPanelText.restartTitle(locale: Locale(identifier: "de")) == "Neu starten")
        #expect(CoMasterPanelText.rollTitle(table: "Loot", locale: Locale(identifier: "en")) == "Roll Loot")
        #expect(CoMasterPanelText.rollTitle(table: "Beute", locale: Locale(identifier: "de")) == "Beute würfeln")
        // A language the module has no words for gets the module's own.
        #expect(CoMasterPanelText.title(of: .room(exit), locale: Locale(identifier: "ja")).contains("3. Stable"))
    }
}
#endif

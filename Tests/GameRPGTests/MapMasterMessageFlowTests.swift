// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
@testable import CharacterRPG
@testable import GameRPG
@testable import MapRPG
@testable import PhotoRPG
@testable import WeatherRPG

@Suite("Map master message flow", .serialized)
@MainActor
struct MapMasterMessageFlowTests {
    @Test("A full Character bootstrap package preserves its portrait link")
    func characterPackagePreservesPortrait() async throws {
        let characterId = UUID()
        let photoId = UUID()
        let sender = try await MockRoot.createGameRoot()
        Self.insertCharacter(id: characterId, photoId: photoId, into: sender)

        let exportedIds = sender.characterRoot.exportControllable.exporting(
            itemIds: ItemModuleIds(ids: [characterId], module: .value)
        )
        #expect(exportedIds.ids[.photo]?.contains(photoId) == true)
        let package = try await sender.characterRoot.gameControllable.createGameData(for: characterId)

        let receiver = try await MockRoot.createGameRoot()
        try await MockRoot.resetTestData(for: receiver.adventureRoot)
        try await MockRoot.resetGameController(for: receiver)
        try await MockRoot.importTestData(into: receiver.adventureRoot)
        receiver.adventureRoot.startGame()
        try await receiver.characterRoot.valueGameControllable.updatePlayer(data: package)

        #expect(receiver.photoRoot.itemController.itemDataModel.items.contains(photoId))
        #expect(receiver.characterRoot.itemController.itemSync(
            for: characterId,
            noGame: true
        )?.photoId == photoId)
    }

    @Test("A map request is answered on its connection: the package, then content and state")
    func directRecoveryIsRequesterOnly() async throws {
        // Given
        let fixture = try await MapMasterRoutingFixture.makeMaster()
        let mapId = fixture.currentMapId
        let reference = await fixture.root.mapRoot.mapGameControllable.shareMap(id: mapId)
        let connectionId = ConnectionController.ID()
        let request = fixture.playerMessage(
            counter: 41,
            type: .reveal,
            subType: .show,
            data: reference
        )

        // When
        await fixture.master.received(request, connectionId: connectionId)

        // Then
        let responses = fixture.directMasterSpy.sendResponseHistory.compactMap { $0 as? GameNetworkModel }
        #expect(fixture.directMasterSpy.calledSendResponseId == 3)
        #expect(fixture.directMasterSpy.calledSendResponseAll == 0)
        #expect(responses.map(\.type) == [.reveal, .update, .update])
        #expect(responses.map(\.subType) == [.show, .generic, .mapState])
        #expect(responses.allSatisfy { $0.data.id == mapId })
        // The package keeps the counter of the request; the live updates are new messages.
        #expect(responses.first?.counter == 41)
        #expect(responses.first?.data.data != nil)
        #expect(responses.dropFirst().allSatisfy { $0.targetId == fixture.playerId })

        // Map acknowledgements are presentation receipts, not availability.
        let acknowledgement = fixture.playerMessage(
            counter: 42,
            type: .reveal,
            subType: .ok,
            data: reference
        )
        _ = try await fixture.master.handleMap(acknowledgement)
        #expect(fixture.root.mapRoot.gameControllable.gameModel.playerReport(for: mapId).isEmpty)
    }

    @Test("A failed Map response is ignored by the master")
    func failedMapResponseIsIgnored() async throws {
        // Given
        let fixture = try await MapMasterRoutingFixture.makeMaster()
        let mapId = fixture.currentMapId
        let reference = await fixture.root.mapRoot.mapGameControllable.shareMap(id: mapId)
        let failed = fixture.playerMessage(
            counter: 43,
            type: .reveal,
            subType: .failed,
            data: reference
        )

        // When
        let response = try await fixture.master.handleMap(failed)

        // Then
        #expect(response == nil)
        #expect(fixture.directMasterSpy.sendResponseHistory.isEmpty)
        #expect(fixture.root.mapRoot.gameControllable.gameModel.playerReport(for: mapId).isEmpty)
    }

    @Test("Map pin group events require the current generation and the newest pin timestamp")
    func mapPinIsCurrentAndGenerationFenced() async throws {
        // Given
        let fixture = try await MapMasterRoutingFixture.makeMaster()
        let mapIds = fixture.root.mapRoot.itemController.itemDataModel.items
        let currentMapId = fixture.currentMapId
        let otherMapId = try #require(mapIds.first { $0 != currentMapId })
        let currentMap = fixture.root.mapRoot.gameController.gameItem(for: currentMapId)
        let otherMap = fixture.root.mapRoot.gameController.gameItem(for: otherMapId)
        let currentPin = MapPinModel(
            id: fixture.playerId,
            name: "Player pin",
            location: .zero,
            isPlayer: true,
            players: [fixture.playerId],
            timeInterval: 1
        )
        currentMap.mapPins.append(currentPin)
        fixture.root.mapRoot.gameController.mapGameModel.playerPins.append(currentPin)

        _ = await fixture.root.mapRoot.gameController.setCurrent(itemId: otherMapId)
        var otherPin = currentPin
        otherPin.location = CGPoint(x: 3, y: 4)
        otherMap.mapPins.append(otherPin)
        _ = await fixture.root.mapRoot.gameController.setCurrent(itemId: currentMapId)

        let reference = await fixture.root.mapRoot.mapGameControllable.shareMap(id: currentMapId)
        let otherReference = await fixture.root.mapRoot.mapGameControllable.shareMap(id: otherMapId)
        let contentVersion = try #require(reference.contentVersion)
        let assetVersion = try #require(reference.assetVersion)
        let otherContentVersion = try #require(otherReference.contentVersion)
        let otherAssetVersion = try #require(otherReference.assetVersion)
        var incomingPin = currentPin
        incomingPin.location = CGPoint(x: 10, y: 12)
        incomingPin.timeInterval = 2

        func command(
            counter: Int = 50,
            pin: MapPinModel? = nil,
            id: UUID = currentMapId,
            contentVersion: Int?,
            assetVersion: Int?
        ) -> GameNetworkModel {
            fixture.playerMessage(
                counter: counter,
                type: .update,
                subType: .mapPin,
                data: NetworkCodableDataType(
                    id: id,
                    type: .map,
                    version: currentMap.version,
                    data: (pin ?? incomingPin).encodeData(),
                    assetVersion: assetVersion,
                    contentVersion: contentVersion
                )
            )
        }

        // When: missing, structurally stale, asset-stale, and non-current
        // commands arrive before the one matching command.
        _ = try await fixture.master.handleMap(command(contentVersion: nil, assetVersion: assetVersion))
        _ = try await fixture.master.handleMap(command(contentVersion: contentVersion, assetVersion: nil))
        _ = try await fixture.master.handleMap(command(
            contentVersion: differentVersion(from: contentVersion),
            assetVersion: assetVersion
        ))
        _ = try await fixture.master.handleMap(command(
            contentVersion: contentVersion,
            assetVersion: differentVersion(from: assetVersion)
        ))
        _ = try await fixture.master.handleMap(command(
            id: otherMapId,
            contentVersion: otherContentVersion,
            assetVersion: otherAssetVersion
        ))

        // Then: no stale command changed either Map.
        #expect(currentMap.mapPins.first { $0.id == fixture.playerId }?.location == .zero)
        #expect(otherMap.mapPins.first { $0.id == fixture.playerId }?.location == otherPin.location)

        // When: the current generation carries the newer pin timestamp.
        let acceptedCommand = command(
            contentVersion: contentVersion,
            assetVersion: assetVersion
        )
        _ = try await fixture.master.handleMap(acceptedCommand)

        // Then: the master applies the group event locally. It does not emit a
        // second canonical mapState because the transport relays the raw event.
        #expect(currentMap.mapPins.first { $0.id == fixture.playerId }?.location == incomingPin.location)
        #expect(fixture.directMasterSpy.sendResponseHistory.isEmpty)

        // When: a later-delivered event has a newer message counter but an
        // older pin timestamp.
        var stalePin = incomingPin
        stalePin.location = CGPoint(x: 20, y: 22)
        stalePin.timeInterval = 1.5
        _ = try await fixture.master.handleMap(command(
            counter: 51,
            pin: stalePin,
            contentVersion: contentVersion,
            assetVersion: assetVersion
        ))

        // Then: the pin payload timestamp, not delivery order, wins.
        #expect(currentMap.mapPins.first { $0.id == fixture.playerId }?.location == incomingPin.location)

        // When: a genuinely newer pin event arrives.
        var newestPin = incomingPin
        newestPin.location = CGPoint(x: 30, y: 32)
        newestPin.timeInterval = 3
        _ = try await fixture.master.handleMap(command(
            counter: 52,
            pin: newestPin,
            contentVersion: contentVersion,
            assetVersion: assetVersion
        ))

        // Then
        let retainedPin = try #require(
            currentMap.mapPins.first { $0.id == fixture.playerId }
        )
        #expect(retainedPin.location == newestPin.location)
        #expect(retainedPin.timeInterval == newestPin.timeInterval)
        #expect(fixture.directMasterSpy.sendResponseHistory.isEmpty)
    }

    @Test("A player lights and puts out a fire their pin stands next to; nobody else does, and only in the flashlight mode")
    func playerSwitchesALight() async throws {
        let fixture = try await MapMasterRoutingFixture.makeMaster()
        let mapId = fixture.currentMapId
        let map = fixture.root.mapRoot.gameController.gameItem(for: mapId)
        let pinId = fixture.playerId
        let pin = MapPinModel(id: pinId, name: "Hero", location: CGPoint(x: 20, y: 20), isPlayer: true, timeInterval: 1)
        map.mapPins.append(pin)
        let fire = MapEntryModel(
            id: UUID(), name: "", content: "",
            coordinates: [CGPoint(x: 25, y: 15), CGPoint(x: 35, y: 15), CGPoint(x: 35, y: 25), CGPoint(x: 25, y: 25)],
            roomType: .furniture, furnitureKind: .fireplace
        )
        map.entries.append(fire)
        map.width = 200
        map.height = 200
        map.pixelsPerMeter = 10
        _ = await fixture.root.mapRoot.mapGameControllable.shareMap(id: mapId)

        var counter = 0
        func request(by sender: UUID, entryId: UUID = fire.id, isStale: Bool = false) throws -> GameNetworkModel {
            counter += 1
            var data = try #require(
                fixture.root.mapRoot.mapGameControllable.networkLightSwitch(itemId: mapId, entryId: entryId, pinId: pinId)
            )
            if isStale {
                // Sent for the content the map had before its last change.
                data = NetworkCodableDataType(
                    id: data.id, type: data.type, version: data.version, data: data.data,
                    assetVersion: data.assetVersion, contentVersion: (data.contentVersion ?? 0) - 1
                )
            }
            return GameNetworkModel(
                counter: counter, proxyCounter: 0, type: .update, subType: .mapState, masterId: fixture.masterId,
                sender: GameSenderModel(id: sender, role: .player, name: "Device", characterId: nil), data: data
            )
        }
        func isBurning() -> Bool { map.entries.first { $0.id == fire.id }?.isBurning == true }

        _ = try await fixture.master.handleMap(request(by: pinId))
        #expect(!isBurning(), "the flashlight mode is off")

        map.setFlashlight(true)
        _ = try await fixture.master.handleMap(request(by: UUID()))
        #expect(!isBurning(), "not the sender's pin")

        let broadcastsBefore = fixture.directMasterSpy.calledSendResponseAll
        _ = try await fixture.master.handleMap(request(by: pinId))
        #expect(isBurning())
        #expect(fixture.directMasterSpy.calledSendResponseAll > broadcastsBefore, "everyone gets the map state")
        _ = try await fixture.master.handleMap(request(by: pinId))
        #expect(!isBurning())

        // Each refusal differs from the request that just worked in one thing only.
        _ = try await fixture.master.handleMap(request(by: pinId, isStale: true))
        #expect(!isBurning(), "sent for an older content of the map")

        let pinIndex = try #require(map.mapPins.firstIndex { $0.id == pinId })
        map.mapPins[pinIndex].location = CGPoint(x: 100, y: 20)
        _ = try await fixture.master.handleMap(request(by: pinId))
        #expect(!isBurning(), "seven meters away is out of reach")

        // A closed door between the pin and the fire.
        map.mapPins[pinIndex].location = CGPoint(x: 15, y: 20)
        let door = MapEntryModel(
            id: UUID(), name: "", content: "",
            coordinates: [CGPoint(x: 22, y: 0), CGPoint(x: 24, y: 0), CGPoint(x: 24, y: 60), CGPoint(x: 22, y: 60)],
            roomType: .door
        )
        map.entries.append(door)
        _ = try await fixture.master.handleMap(request(by: pinId))
        #expect(!isBurning(), "behind a closed door")

        // The door is in reach, but it is no light: a light switch must not open it.
        _ = try await fixture.master.handleMap(request(by: pinId, entryId: door.id))
        #expect(map.entries.first { $0.id == door.id }?.isOpenDoor == false)

        map.toggle(door.id)
        _ = try await fixture.master.handleMap(request(by: pinId))
        #expect(isBurning(), "through the open door")
    }

    @Test("A player move that opens hex cells sends the map state, so the next move is not stale")
    func moveOpeningCellsSendsTheMap() async throws {
        // Given: a row of hex cells in the dark, the player's pin on the first one.
        let fixture = try await MapMasterRoutingFixture.makeMaster()
        let mapId = fixture.currentMapId
        let map = fixture.root.mapRoot.gameController.gameItem(for: mapId)
        let pinId = fixture.playerId
        let pin = MapPinModel(id: pinId, name: "Hero", location: CGPoint(x: 10, y: 10), isPlayer: true, timeInterval: 1)
        map.width = 120
        map.height = 20
        map.pixelsPerMeter = 10
        map.entries = (0..<6).map { index in
            let x = Double(index) * 20
            return MapEntryModel(
                id: UUID(), name: "", content: "",
                coordinates: [CGPoint(x: x, y: 0), CGPoint(x: x + 20, y: 0), CGPoint(x: x + 20, y: 20), CGPoint(x: x, y: 20)],
                isHexGrid: true
            )
        }
        map.mapPins = [pin]
        map.setFlashlight(true)
        let reference = await fixture.root.mapRoot.mapGameControllable.shareMap(id: mapId)
        var moved = pin
        moved.location = CGPoint(x: 70, y: 10)
        moved.timeInterval = 2
        let assetVersion = try #require(reference.assetVersion)
        let contentVersion = try #require(reference.contentVersion)
        let message = GameNetworkModel(
            counter: 1, proxyCounter: 0, type: .update, subType: .mapPin, masterId: fixture.masterId,
            sender: GameSenderModel(id: pinId, role: .player, name: "Device", characterId: nil),
            data: NetworkCodableDataType(
                id: mapId, type: .map, version: map.version, data: moved.encodeData(),
                assetVersion: assetVersion, contentVersion: contentVersion
            )
        )

        // When
        let broadcastsBefore = fixture.directMasterSpy.calledSendResponseAll
        _ = try await fixture.master.handleMap(message)

        // Then
        #expect(map.entries.map(\.isShown) == [true, true, true, true, true, false])
        #expect(fixture.directMasterSpy.calledSendResponseAll > broadcastsBefore, "everyone gets the opened cells")
    }

    @Test("A player pin moves for the devices the game master gave it, observers included")
    func delegatedPinControl() async throws {
        // Given: a table player's pin that the connected player and an observer may move.
        let fixture = try await MapMasterRoutingFixture.makeMaster()
        let mapId = fixture.currentMapId
        let map = fixture.root.mapRoot.gameController.gameItem(for: mapId)
        let tablePinId = UUID()
        let observerId = UUID()
        let strangerId = UUID()
        let tablePin = MapPinModel(id: tablePinId, name: "Hero", location: .zero, isPlayer: true, players: [tablePinId], timeInterval: 1)
        map.mapPins.append(tablePin)
        fixture.root.mapRoot.gameController.mapGameModel.playerPins.append(tablePin)
        fixture.root.mapRoot.gameController.setPlayerPinControllers([tablePinId: [fixture.playerId, observerId]])
        #expect(map.mapPins.first { $0.id == tablePinId }?.players
            == [tablePinId] + [fixture.playerId, observerId].sorted { $0.uuidString < $1.uuidString })

        let reference = await fixture.root.mapRoot.mapGameControllable.shareMap(id: mapId)
        let contentVersion = try #require(reference.contentVersion)
        let assetVersion = try #require(reference.assetVersion)
        func move(
            by id: UUID,
            role: GameType,
            to location: CGPoint,
            at time: TimeInterval,
            versions: (content: Int?, asset: Int?)? = nil
        ) -> GameNetworkModel {
            var pin = tablePin
            pin.location = location
            pin.timeInterval = time
            return GameNetworkModel(
                counter: Int(time) * 10,
                proxyCounter: 0,
                type: .update,
                subType: .mapPin,
                masterId: fixture.masterId,
                sender: GameSenderModel(id: id, role: role, name: "Device", characterId: nil),
                data: NetworkCodableDataType(
                    id: mapId,
                    type: .map,
                    version: map.version,
                    data: pin.encodeData(),
                    assetVersion: versions?.asset ?? assetVersion,
                    contentVersion: versions?.content ?? contentVersion
                )
            )
        }
        func location() -> CGPoint? { map.mapPins.first { $0.id == tablePinId }?.location }

        // When/Then: a player and an observer that were not given the pin cannot move it.
        _ = try await fixture.master.handleMap(move(by: strangerId, role: .player, to: CGPoint(x: 1, y: 1), at: 2))
        let strangerObserver = move(by: strangerId, role: .observer, to: CGPoint(x: 2, y: 2), at: 3)
        if let normalized = fixture.master.normalizedObserverMessage(strangerObserver) {
            _ = try await fixture.master.handleMap(normalized)
        }
        #expect(location() == .zero)

        // When/Then: the delegated player moves it (a relayed group event).
        _ = try await fixture.master.handleMap(move(by: fixture.playerId, role: .player, to: CGPoint(x: 10, y: 12), at: 4))
        #expect(location() == CGPoint(x: 10, y: 12))

        // When/Then: the delegated observer moves it; the master sends the map state.
        let broadcastsBefore = fixture.directMasterSpy.calledSendResponseAll
        let observerMove = try #require(fixture.master.normalizedObserverMessage(
            move(by: observerId, role: .observer, to: CGPoint(x: 20, y: 22), at: 5)
        ))
        _ = try await fixture.master.handleMap(observerMove)
        #expect(location() == CGPoint(x: 20, y: 22))
        #expect(fixture.directMasterSpy.calledSendResponseAll > broadcastsBefore)

        // When/Then: taking the observer off the list stops it.
        fixture.root.mapRoot.gameController.setPlayerPinControllers([tablePinId: [fixture.playerId]])
        let updated = await fixture.root.mapRoot.mapGameControllable.shareMap(id: mapId)
        let lateMove = move(
            by: observerId,
            role: .observer,
            to: CGPoint(x: 30, y: 32),
            at: 6,
            versions: (updated.contentVersion, updated.assetVersion)
        )
        if let normalized = fixture.master.normalizedObserverMessage(lateMove) {
            _ = try await fixture.master.handleMap(normalized)
        }
        #expect(location() == CGPoint(x: 20, y: 22))
    }

    @Test("A player reuses the accepted Map generation for pin updates")
    func playerPinUsesAuthoritativeImportedGeneration() async throws {
        // Given: the master exports one complete generation containing the
        // player's authoritative session pin.
        let fixture = try await MapMasterRoutingFixture.makeMaster()
        let mapId = fixture.currentMapId
        let masterMap = fixture.root.mapRoot.gameController.gameItem(for: mapId)
        let initialPin = MapPinModel(
            id: fixture.playerId,
            name: fixture.playerName,
            location: CGPoint(x: 4, y: 6),
            isShown: true,
            isPlayer: true,
            players: [fixture.playerId],
            timeInterval: 1
        )
        masterMap.mapPins.removeAll { $0.id == fixture.playerId }
        masterMap.mapPins.append(initialPin)
        let fullMap = try await fixture.root.mapRoot.mapGameControllable.createMapGameData(
            for: mapId
        )

        // And: a separate player root imports that package through the real
        // PlayerController path, which records the sender-computed generation.
        let playerRoot = try await MockRoot.createGameRoot()
        try await MockRoot.resetTestData(for: playerRoot.adventureRoot)
        try await MockRoot.resetGameController(for: playerRoot)
        playerRoot.gameModel.reset(
            gameConfig: GameConfigModel(
                id: fixture.playerId,
                state: .started,
                master: MasterGameModel(
                    id: fixture.masterId,
                    type: .master,
                    name: "Map master"
                )
            ),
            gameRoster: GameRosterModel(players: [
                PlayerGameModel(
                    id: fixture.playerId,
                    type: .player,
                    name: fixture.playerName
                ),
            ])
        )
        let player = PlayerController(root: playerRoot, asGameMaster: false)
        let show = GameNetworkModel(
            counter: 80,
            proxyCounter: 0,
            type: .reveal,
            subType: .show,
            masterId: fixture.masterId,
            sender: GameSenderModel(
                id: fixture.masterId,
                role: .master,
                name: "Map master",
                characterId: nil
            ),
            data: fullMap
        )
        _ = try await player.handleMap(show)

        let playerMap = playerRoot.mapRoot.gameController.gameItem(for: mapId)
        // Simulate a cross-platform Codable normalization difference. The
        // locally recomputed content digest is deliberately not authoritative.
        playerMap.pinScale += 0.125
        #expect(
            playerRoot.mapRoot.gameController.mapContentVersion(for: mapId)
                != fullMap.contentVersion
        )

        // When: the player moves its pin and builds the ordinary UI payload.
        let movedLocation = CGPoint(x: 31, y: 47)
        #expect(playerRoot.mapRoot.gameController.movePin(
            itemId: mapId,
            pinId: fixture.playerId,
            location: movedLocation
        ))
        let playerUpdate = try #require(
            playerRoot.mapRoot.gameController.networkPin(
                itemId: mapId,
                pinId: fixture.playerId
            )
        )

        // Then: the payload retains the accepted master's generation instead
        // of the player's divergent local digest, so the master authorizes it.
        #expect(playerUpdate.version == fullMap.version)
        #expect(playerUpdate.assetVersion == fullMap.assetVersion)
        #expect(playerUpdate.contentVersion == fullMap.contentVersion)
        let proxyReplay = playerRoot.mapRoot.gameController.networkMapUpdate(for: mapId)
        #expect(proxyReplay.version == fullMap.version)
        #expect(proxyReplay.assetVersion == fullMap.assetVersion)
        #expect(proxyReplay.contentVersion == fullMap.contentVersion)

        // A proxy host validates its private client against that same cached
        // master token, rather than its divergent local Map representation.
        var proxyPin = try #require(MapPinModel.decodeData(of: playerUpdate.data))
        proxyPin.isHighlighted.toggle()
        proxyPin.timeInterval = proxyPin.timeInterval.nextUp
        let proxyUpdate = NetworkCodableDataType(
            id: mapId,
            type: .map,
            version: fullMap.version,
            data: proxyPin.encodeData(),
            assetVersion: fullMap.assetVersion,
            contentVersion: fullMap.contentVersion
        )
        #expect(playerRoot.mapRoot.gameController.updatePinIfCurrentGeneration(
            itemId: mapId,
            data: proxyUpdate,
            playerId: fixture.playerId
        ))

        let command = fixture.playerMessage(
            counter: 81,
            type: .update,
            subType: .mapPin,
            data: playerUpdate
        )
        _ = try await fixture.master.handleMap(command)
        #expect(
            masterMap.mapPins.first { $0.id == fixture.playerId }?.location
                == movedLocation
        )

        let highlightedUpdate = try #require(
            playerRoot.mapRoot.gameController.networkPin(
                itemId: mapId,
                pinId: fixture.playerId
            )
        )
        _ = try await fixture.master.handleMap(fixture.playerMessage(
            counter: 82,
            type: .update,
            subType: .mapPin,
            data: highlightedUpdate
        ))
        #expect(
            masterMap.mapPins.first { $0.id == fixture.playerId }?.isHighlighted
                == true
        )
        // Map pins are already group events. The master validates and applies
        // them, but does not duplicate either event as a full mapState.
        #expect(fixture.directMasterSpy.sendResponseHistory.isEmpty)
    }

    @Test("A master battle-round update presents the shared round and attacker on a player")
    func masterBattleRoundUpdateAppliesOnPlayer() async throws {
        // Given: the master starts a battle using a session player pin.
        let fixture = try await MapMasterRoutingFixture.makeMaster()
        let mapId = fixture.currentMapId
        let characterId = UUID()
        fixture.root.characterRoot.itemController.replace(
            model: ValueModel(id: characterId, name: "Battle hero"),
            isInsert: true
        )
        let masterMap = fixture.root.mapRoot.gameController.gameItem(for: mapId)
        let playerPin = MapPinModel(
            id: fixture.playerId,
            name: fixture.playerName,
            characterId: characterId,
            location: CGPoint(x: 20, y: 30),
            isPlayer: true,
            players: [fixture.playerId]
        )
        masterMap.mapPins.removeAll { $0.id == fixture.playerId }
        masterMap.mapPins.append(playerPin)
        fixture.root.mapRoot.gameController.mapGameModel.playerPins = [playerPin]
        #expect(fixture.root.mapRoot.gameController.startBattle(itemId: mapId))
        #expect(fixture.root.mapRoot.gameController.nextBattleRound(itemId: mapId))
        let fullMap = try await fixture.root.mapRoot.mapGameControllable.createMapGameData(
            for: mapId
        )
        let battleUpdate = try #require(
            fixture.root.mapRoot.mapGameControllable.networkBattleRoundUpdate(for: mapId)
        )

        // And: a separate player accepts the same authoritative Map generation.
        let playerRoot = try await MockRoot.createGameRoot()
        try await MockRoot.resetTestData(for: playerRoot.adventureRoot)
        try await MockRoot.resetGameController(for: playerRoot)
        playerRoot.gameModel.reset(
            gameConfig: GameConfigModel(
                id: fixture.playerId,
                state: .started,
                master: MasterGameModel(
                    id: fixture.masterId,
                    type: .master,
                    name: "Map master"
                )
            ),
            gameRoster: GameRosterModel(players: [
                PlayerGameModel(
                    id: fixture.playerId,
                    type: .player,
                    name: fixture.playerName,
                    characterId: characterId
                ),
            ])
        )
        let player = PlayerController(root: playerRoot, asGameMaster: false)
        let sender = GameSenderModel(
            id: fixture.masterId,
            role: .master,
            name: "Map master",
            characterId: nil
        )
        _ = try await player.handleMap(GameNetworkModel(
            counter: 90,
            proxyCounter: 0,
            type: .reveal,
            subType: .show,
            masterId: fixture.masterId,
            sender: sender,
            data: fullMap
        ))

        // When
        _ = try await player.handleMap(GameNetworkModel(
            counter: 91,
            proxyCounter: 0,
            type: .update,
            subType: .battleRound,
            masterId: fixture.masterId,
            sender: sender,
            data: battleUpdate
        ))

        // Then
        let playerBattle = playerRoot.mapRoot.mapGameControllable.battleRoundModel
        #expect(playerBattle.isRunning)
        #expect(playerBattle.mapId == mapId)
        #expect(playerBattle.roundCounter == 1)
        #expect(playerBattle.activePinId == fixture.playerId)
        #expect(player.gameModel.gameUpdateType == .map)
    }

    @Test("A player pin highlight updates battle defenders without a canonical rebroadcast")
    func playerHighlightSynchronizesBattleDefenders() async throws {
        // Given
        let fixture = try await MapMasterRoutingFixture.makeMaster()
        let mapId = fixture.currentMapId
        let playerCharacterId = UUID()
        let defenderCharacterId = UUID()
        fixture.root.characterRoot.itemController.replace(
            model: ValueModel(id: playerCharacterId, name: "Battle hero"),
            isInsert: true
        )
        fixture.root.characterRoot.itemController.replace(
            model: ValueModel(id: defenderCharacterId, name: "Target"),
            isInsert: true
        )
        let map = fixture.root.mapRoot.gameController.gameItem(for: mapId)
        let playerPin = MapPinModel(
            id: fixture.playerId,
            name: fixture.playerName,
            characterId: playerCharacterId,
            location: CGPoint(x: 10, y: 10),
            isPlayer: true,
            players: [fixture.playerId]
        )
        let defenderPin = MapPinModel(
            id: UUID(),
            name: "Target",
            characterId: defenderCharacterId,
            location: CGPoint(x: 40, y: 40),
            isShown: true
        )
        map.mapPins.removeAll { $0.id == fixture.playerId }
        map.mapPins.append(contentsOf: [playerPin, defenderPin])
        fixture.root.mapRoot.gameController.mapGameModel.playerPins = [playerPin]
        #expect(fixture.root.mapRoot.gameController.startBattle(itemId: mapId))
        let attacker = try #require(
            fixture.root.mapRoot.mapGameControllable.battleRoundModel.combatant(
                pinId: fixture.playerId
            )
        )
        #expect(fixture.root.mapRoot.gameController.activateBattleAttacker(
            itemId: mapId,
            combatantId: attacker.id
        ))
        let generation = await fixture.root.mapRoot.mapGameControllable.shareMap(id: mapId)

        func command(for pin: MapPinModel, counter: Int) -> GameNetworkModel {
            fixture.playerMessage(
                counter: counter,
                type: .update,
                subType: .mapPin,
                data: NetworkCodableDataType(
                    id: mapId,
                    type: .map,
                    version: generation.version,
                    data: pin.encodeData(),
                    assetVersion: generation.assetVersion,
                    contentVersion: generation.contentVersion
                )
            )
        }

        // When: the player highlights a visible foreign pin.
        var highlightedDefender = defenderPin
        highlightedDefender.isHighlighted = true
        highlightedDefender.timeInterval = Date.now.timeIntervalSince1970
        _ = try await fixture.master.handleMap(command(for: highlightedDefender, counter: 92))

        // Then: it becomes a defender for the active attacker. The incoming
        // map-pin event is already relayed to the group, so the master emits no
        // additional canonical mapState.
        let battle = fixture.root.mapRoot.mapGameControllable.battleRoundModel
        let defender = try #require(battle.combatant(pinId: defenderPin.id))
        let entry = try #require(battle.activeEntry)
        #expect(entry.defenderIds == [defender.id])
        #expect(map.mapPins.first { $0.id == defenderPin.id }?.isHighlighted == true)
        #expect(fixture.directMasterSpy.sendResponseHistory.isEmpty)

        // When: the active player tries to remove its own mandatory highlight.
        var dehighlightedAttacker = try #require(
            map.mapPins.first { $0.id == fixture.playerId }
        )
        dehighlightedAttacker.isHighlighted = false
        dehighlightedAttacker.timeInterval = max(
            Date.now.timeIntervalSince1970,
            dehighlightedAttacker.timeInterval.nextUp
        )
        _ = try await fixture.master.handleMap(command(for: dehighlightedAttacker, counter: 93))

        // Then: synchronization repairs the attacker locally. Every receiver
        // performs the same deterministic battle synchronization after
        // accepting the group event, so no full mapState repair is needed.
        #expect(map.mapPins.first { $0.id == fixture.playerId }?.isHighlighted == true)
        #expect(try #require(battle.activeEntry).defenderIds == [defender.id])
        #expect(fixture.directMasterSpy.sendResponseHistory.isEmpty)
    }

    @Test("Proxy serves only a complete Map matching the requested asset and content generations")
    func proxyMapRepairChecksVersions() async throws {
        // Given
        let fixture = try await MapMasterRoutingFixture.makeProxyHost()
        let mapId = fixture.currentMapId
        let reference = await fixture.root.mapRoot.mapGameControllable.shareMap(id: mapId)
        let assetVersion = try #require(reference.assetVersion)
        let contentVersion = try #require(reference.contentVersion)
        let proxyConnectionId = ConnectionController.ID()

        func request(counter: Int, assetVersion: Int, contentVersion: Int) -> GameNetworkModel {
            fixture.proxyMessage(
                counter: counter,
                type: .reveal,
                subType: .show,
                data: NetworkCodableDataType(
                    id: mapId,
                    type: .map,
                    version: reference.version,
                    assetVersion: assetVersion,
                    contentVersion: contentVersion
                )
            )
        }

        // When: either requested generation differs from the host copy.
        await fixture.master.receivedServerProxy(
            request(
                counter: 61,
                assetVersion: differentVersion(from: assetVersion),
                contentVersion: contentVersion
            ),
            connectionId: proxyConnectionId
        )
        await fixture.master.receivedServerProxy(
            request(
                counter: 62,
                assetVersion: assetVersion,
                contentVersion: differentVersion(from: contentVersion)
            ),
            connectionId: proxyConnectionId
        )

        // Then: both requests go to the real master and no stale package is
        // served to the proxy client.
        #expect(fixture.directPlayerSpy.calledRequest == 2)
        #expect(fixture.proxyMasterSpy.calledSendResponseAll == 0)
        let forwarded = fixture.directPlayerSpy.requestHistory.compactMap { $0 as? GameNetworkModel }
        #expect(forwarded.count == 2)
        #expect(forwarded.first?.data.assetVersion == differentVersion(from: assetVersion))
        #expect(forwarded.first?.data.contentVersion == contentVersion)
        #expect(forwarded.last?.data.assetVersion == assetVersion)
        #expect(forwarded.last?.data.contentVersion == differentVersion(from: contentVersion))

        // When: the exact local generations are requested.
        await fixture.master.receivedServerProxy(
            request(
                counter: 63,
                assetVersion: assetVersion,
                contentVersion: contentVersion
            ),
            connectionId: proxyConnectionId
        )

        // Then
        #expect(fixture.directPlayerSpy.calledRequest == 2)
        #expect(fixture.proxyMasterSpy.calledSendResponseAll == 0)
        // The package, followed by the content and the state of the host's map.
        let localResponses = fixture.proxyMasterSpy.sendResponseHistory.compactMap { $0 as? GameNetworkModel }
        #expect(localResponses.map(\.subType) == [.show, .generic, .mapState])
        let localResponse = try #require(localResponses.first)
        #expect(localResponse.sender.isMaster)
        #expect(localResponse.counter == 63)
        #expect(localResponse.data.id == mapId)
        #expect(localResponse.data.assetVersion == assetVersion)
        #expect(localResponse.data.contentVersion == contentVersion)
        #expect(localResponse.data.data != nil)
    }

    @Test("Proxy remaps an exact Map request when its background bytes are unavailable")
    func proxyMapRepairRejectsMissingBackgroundData() async throws {
        // Given
        let fixture = try await MapMasterRoutingFixture.makeProxyHost()
        let mapId = fixture.currentMapId
        let reference = await fixture.root.mapRoot.mapGameControllable.shareMap(id: mapId)
        let backgroundId = try #require(
            fixture.root.mapRoot.gameController.gameItem(for: mapId).photoId
        )
        let background = fixture.root.photoRoot.gameController.gameItem(for: backgroundId)
        let originalFile = try #require(background.fileUrl)
        let contentHash = try #require(originalFile.contentHash)
        background.fileUrl = unavailableFileUrl(
            preserving: originalFile,
            contentHash: contentHash,
            path: "/missing/proxy-map-background.png"
        )
        let localReference = await fixture.root.mapRoot.mapGameControllable.shareMap(id: mapId)
        #expect(localReference.assetVersion == reference.assetVersion)
        #expect(localReference.contentVersion == reference.contentVersion)
        #expect(
            await !fixture.root.mapRoot.mapGameControllable.hasBackgroundImage(itemId: mapId)
        )
        let request = fixture.proxyMessage(
            counter: 64,
            type: .reveal,
            subType: .show,
            data: reference
        )

        // When
        await fixture.master.receivedServerProxy(request, connectionId: UUID())

        // Then
        #expect(fixture.proxyMasterSpy.calledSendResponseAll == 0)
        #expect(fixture.directPlayerSpy.calledRequest == 1)
        let forwarded = try #require(fixture.directPlayerSpy.requestData as? GameNetworkModel)
        #expect(forwarded.data.assetVersion == reference.assetVersion)
        #expect(forwarded.data.contentVersion == reference.contentVersion)
    }

    @Test("Proxy remaps an exact Map request when a pin Photo has no local bytes")
    func proxyMapRepairRejectsMissingPinPhotoData() async throws {
        // Given
        let fixture = try await MapMasterRoutingFixture.makeProxyHost()
        let mapId = fixture.currentMapId
        let map = fixture.root.mapRoot.gameController.gameItem(for: mapId)
        let backgroundId = try #require(map.photoId)
        _ = await fixture.root.photoRoot.gameControllable.share(id: backgroundId)
        let backgroundFile = try #require(
            fixture.root.photoRoot.gameController.gameItem(for: backgroundId).fileUrl
        )
        let contentHash = try #require(backgroundFile.contentHash)
        let pinPhotoId = UUID()
        let pinPhoto = PhotoModel(
            id: pinPhotoId,
            name: "Proxy pin Photo",
            fileUrl: backgroundFile
        )
        fixture.root.photoRoot.itemController.replace(
            model: pinPhoto,
            isInsert: true
        )
        map.mapPins.append(
            MapPinModel(
                id: UUID(),
                name: "Photo pin",
                photoId: pinPhotoId,
                // Placed outside every room: an unplaced pin belongs to the first room, which may
                // be hidden (CODE_AUDIT_28 §5.6).
                location: CGPoint(x: 1_000_000, y: 1_000_000)
            )
        )
        let reference = await fixture.root.mapRoot.mapGameControllable.shareMap(id: mapId)
        pinPhoto.fileUrl = unavailableFileUrl(
            preserving: backgroundFile,
            contentHash: contentHash,
            path: "/missing/proxy-map-pin-photo.png"
        )
        let localReference = await fixture.root.mapRoot.mapGameControllable.shareMap(id: mapId)
        #expect(localReference.assetVersion == reference.assetVersion)
        #expect(localReference.contentVersion == reference.contentVersion)
        #expect(await fixture.root.mapRoot.mapGameControllable.hasBackgroundImage(itemId: mapId))
        #expect(
            await fixture.root.mapRoot.mapGameControllable.missingMapImages(itemId: mapId).contains {
                $0.id == pinPhotoId
            }
        )
        let request = fixture.proxyMessage(
            counter: 65,
            type: .reveal,
            subType: .show,
            data: reference
        )

        // When
        await fixture.master.receivedServerProxy(request, connectionId: UUID())

        // Then
        #expect(fixture.proxyMasterSpy.calledSendResponseAll == 0)
        #expect(fixture.directPlayerSpy.calledRequest == 1)
        let forwarded = try #require(fixture.directPlayerSpy.requestData as? GameNetworkModel)
        #expect(forwarded.data.assetVersion == reference.assetVersion)
        #expect(forwarded.data.contentVersion == reference.contentVersion)
    }

    @Test("A matching Character reference republishes refreshed player-pin metadata")
    func characterReferenceRefreshesMapPin() async throws {
        try await assertCharacterCompletionRefreshesMapPin(includesPackage: false)
    }

    @Test("A full Character package republishes refreshed player-pin metadata")
    func characterPackageRefreshesMapPin() async throws {
        try await assertCharacterCompletionRefreshesMapPin(includesPackage: true)
    }

    private func assertCharacterCompletionRefreshesMapPin(includesPackage: Bool) async throws {
        // Given
        let characterId = UUID()
        let photoId = UUID()
        let playerPackage: NetworkCodableDataType?
        if includesPackage {
            // Build the upload on a separate player root. The master must not
            // already own this Character: this is the normal mismatched/missing
            // bootstrap path that the full package is meant to complete.
            let playerRoot = try await MockRoot.createGameRoot()
            Self.insertCharacter(
                id: characterId,
                photoId: photoId,
                into: playerRoot
            )
            #expect(playerRoot.photoRoot.itemController.itemDataModel.items.contains(photoId))
            #expect(playerRoot.characterRoot.itemController.itemSync(
                for: characterId,
                noGame: true
            )?.photoId == photoId)
            let exportedIds = playerRoot.characterRoot.exportControllable.exporting(
                itemIds: ItemModuleIds(ids: [characterId], module: .value)
            )
            #expect(exportedIds.ids[.photo]?.contains(photoId) == true)
            playerPackage = try await playerRoot.characterRoot.gameControllable.createGameData(
                for: characterId
            )
        } else {
            playerPackage = nil
        }

        let fixture = try await MapMasterRoutingFixture.makeMaster()
        if !includesPackage {
            Self.insertCharacter(
                id: characterId,
                photoId: photoId,
                into: fixture.root
            )
        }
        let mapId = fixture.currentMapId
        let stalePin = MapPinModel(
            id: fixture.playerId,
            name: "Bootstrap pin",
            photoId: nil,
            characterId: nil,
            isPlayer: true,
            players: [fixture.playerId]
        )
        fixture.root.mapRoot.gameController.gameItem(for: mapId).mapPins.append(stalePin)
        fixture.root.mapRoot.gameController.mapGameModel.playerPins.append(stalePin)
        let package = if let playerPackage {
            playerPackage
        } else {
            try await fixture.root.characterRoot.gameControllable.createGameData(for: characterId)
        }
        let data = if includesPackage {
            package
        } else {
            NetworkCodableDataType(
                id: package.id,
                type: package.type,
                version: package.version
            )
        }
        let message = fixture.playerMessage(
            counter: includesPackage ? 72 : 71,
            type: .update,
            subType: .store,
            characterId: characterId,
            data: data
        )
        #expect(message.senderType == .player)
        #expect(message.sender.characterId == characterId)
        #expect(message.data.id == characterId)
        #expect((message.data.data != nil) == includesPackage)

        // When
        let response = try await fixture.master.handleValue(message)

        // Then
        #expect(response == nil)
        if includesPackage {
            #expect(fixture.root.photoRoot.itemController.itemDataModel.items.contains(photoId))
            #expect(fixture.root.characterRoot.itemController.itemSync(
                for: characterId,
                noGame: true
            )?.photoId == photoId)
        }
        let refreshedPin = try #require(
            fixture.root.mapRoot.gameController.gameItem(for: mapId).mapPins.first {
                $0.id == fixture.playerId
            }
        )
        #expect(refreshedPin.name == fixture.playerName)
        #expect(refreshedPin.characterId == characterId)
        #expect(refreshedPin.photoId == photoId)

        let broadcasts = fixture.directMasterSpy.sendResponseHistory.compactMap { $0 as? GameNetworkModel }
        #expect(broadcasts.map(\.subType) == [.generic, .mapState])
        #expect(broadcasts.allSatisfy { $0.type == .update && $0.data.id == mapId })
        #expect(broadcasts.first?.data.contentVersion == broadcasts.last?.data.contentVersion)
    }

    @Test("Reshowing a Map after a Photo restores map presentation for the co-located master player")
    func reshowingMapAfterPhotoRestoresLocalMasterPresentation() async throws {
        // Given - a master with a co-located local player, mirroring a single
        // device running the game master and its own display/external screen.
        let fixture = try await MapMasterRoutingFixture.makeMaster()
        let mapId = fixture.currentMapId
        let backgroundPhotoId = try #require(
            fixture.root.mapRoot.gameController.gameItem(for: mapId).photoId
        )
        let localMasterPlayer = PlayerController(root: fixture.root, asGameMaster: true)
        fixture.root.gameModel.playerController = localMasterPlayer

        // When - the master shows the Map (first full send).
        let mapReference = await fixture.root.mapRoot.mapGameControllable.shareMap(id: mapId)
        await fixture.master.show(for: mapReference)

        // Then - the co-located player presents the Map.
        #expect(localMasterPlayer.gameModel.gameUpdateType == .map)
        #expect(fixture.root.mapRoot.gameControllable.gameModel.currentItemId == mapId)

        // When - the master shows a Photo. With the Map on screen it opens on the Map; full
        // screen it covers the Map.
        let photoReference = await fixture.root.photoRoot.gameControllable.share(id: backgroundPhotoId)
        await fixture.master.show(for: photoReference)
        #expect(localMasterPlayer.gameModel.gameUpdateType == .map)
        #expect(fixture.root.mapRoot.photoPopover.photo?.itemId == backgroundPhotoId)
        localMasterPlayer.requestMapPhotoMode(.fullScreen)
        #expect(localMasterPlayer.gameModel.gameUpdateType == .photo)

        // When - the master re-shows the same Map. It was already sent in
        // full, so this reshow carries only the reference.
        let reshowReference = await fixture.root.mapRoot.mapGameControllable.shareMap(id: mapId)
        await fixture.master.show(for: reshowReference)

        // Then - the co-located master's own screen (and any external
        // screen driven by the same state) must present the Map again,
        // without falling back to an unnecessary repair round trip.
        #expect(localMasterPlayer.gameModel.gameUpdateType == .map)
        #expect(fixture.root.mapRoot.gameControllable.gameModel.currentItemId == mapId)
        // Showing the Map again closes the photo on it.
        #expect(fixture.root.mapRoot.photoPopover.photo == nil)
        #expect(localMasterPlayer.gameModel.mapPhoto.presentation == nil)
    }

    @Test("A weather the game master shows without a map is shown full screen on the master's own screen")
    func weatherWithoutMapOnLocalMaster() async throws {
        let fixture = try await MapMasterRoutingFixture.makeMaster()
        let localMasterPlayer = PlayerController(root: fixture.root, asGameMaster: true)
        fixture.root.gameModel.playerController = localMasterPlayer
        let photoId = try #require(fixture.root.mapRoot.gameController.gameItem(for: fixture.currentMapId).photoId)
        let weatherId = await fixture.root.weatherRoot.itemController.addNew(type: .scenario)
        fixture.root.weatherRoot.editController.reset(name: "Storm front", itemId: weatherId, forceSave: false)
        fixture.root.weatherRoot.editController.add(photoId: photoId, itemId: weatherId, forceSave: false)

        let reference = await fixture.root.weatherRoot.weatherGameControllable.shareWeather(id: weatherId)
        await fixture.master.show(for: reference)

        #expect(localMasterPlayer.gameModel.gameUpdateType == .weather)
        #expect(fixture.root.weatherRoot.gameControllable.gameModel.currentItemId == weatherId)
        #expect(fixture.root.mapRoot.photoPopover.photo == nil)
    }

    private static func insertCharacter(id: UUID, photoId: UUID, into root: GameRoot) {
        root.photoRoot.itemController.replace(
            model: PhotoModel(id: photoId, name: "Player portrait"),
            isInsert: true,
            forceSave: true
        )
        root.characterRoot.itemController.replace(
            model: ValueModel(
                id: id,
                name: "Player Character",
                category: .character,
                photoId: photoId,
                photos: [photoId]
            ),
            isInsert: true,
            forceSave: true
        )
    }
}

@MainActor
private struct MapMasterRoutingFixture {
    let root: GameRoot
    let master: MasterController
    let directMasterSpy: MasterNetworkControllableMock
    let directPlayerSpy: PlayerStoreAbstractionMock
    let proxyMasterSpy: MasterNetworkControllableMock
    let playerId: UUID
    let proxyPlayerId: UUID
    let playerName: String
    let currentMapId: UUID
    let masterId: UUID

    static func makeMaster() async throws -> Self {
        let base = try await makeBase()
        let masterConfig = GameConfigModel(
            id: base.masterId,
            state: .started,
            master: MasterGameModel(
                id: base.masterId,
                type: .master,
                name: "Map master"
            )
        )
        base.root.gameModel.reset(
            gameConfig: masterConfig,
            gameRoster: GameRosterModel(players: [
                PlayerGameModel(
                    id: base.playerId,
                    type: .player,
                    name: base.playerName
                ),
            ])
        )
        let master = MasterController(root: base.root, asProxy: false)
        let currentMapId = try await prepareMap(in: base.root)
        return Self(
            root: base.root,
            master: master,
            directMasterSpy: base.directMasterSpy,
            directPlayerSpy: base.directPlayerSpy,
            proxyMasterSpy: base.proxyMasterSpy,
            playerId: base.playerId,
            proxyPlayerId: base.proxyPlayerId,
            playerName: base.playerName,
            currentMapId: currentMapId,
            masterId: base.masterId
        )
    }

    static func makeProxyHost() async throws -> Self {
        let base = try await makeBase()
        let masterModel = MasterGameModel(
            id: base.masterId,
            type: .master,
            name: "Map master"
        )
        base.root.gameModel.reset(
            gameConfig: GameConfigModel(
                id: base.playerId,
                state: .started,
                master: masterModel
            ),
            gameRoster: GameRosterModel(players: [
                PlayerGameModel(
                    id: base.playerId,
                    type: .player,
                    name: base.playerName
                ),
            ])
        )
        let player = PlayerController(root: base.root, asGameMaster: false)
        base.root.gameModel.playerController = player
        let master = try #require(player.proxyMasterController)
        let currentMapId = try await prepareMap(in: base.root)
        return Self(
            root: base.root,
            master: master,
            directMasterSpy: base.directMasterSpy,
            directPlayerSpy: base.directPlayerSpy,
            proxyMasterSpy: base.proxyMasterSpy,
            playerId: base.playerId,
            proxyPlayerId: base.proxyPlayerId,
            playerName: base.playerName,
            currentMapId: currentMapId,
            masterId: base.masterId
        )
    }

    func playerMessage(
        counter: Int,
        type: RPGMessageType,
        subType: RPGMessageActionType,
        characterId: UUID? = nil,
        data: NetworkCodableDataType
    ) -> GameNetworkModel {
        GameNetworkModel(
            counter: counter,
            proxyCounter: 0,
            type: type,
            subType: subType,
            masterId: masterId,
            sender: GameSenderModel(
                id: playerId,
                role: .player,
                name: playerName,
                characterId: characterId
            ),
            data: data
        )
    }

    func proxyMessage(
        counter: Int,
        type: RPGMessageType,
        subType: RPGMessageActionType,
        data: NetworkCodableDataType
    ) -> GameNetworkModel {
        GameNetworkModel(
            counter: counter,
            proxyCounter: 1,
            type: type,
            subType: subType,
            masterId: masterId,
            sender: GameSenderModel(
                id: proxyPlayerId,
                role: .proxy,
                name: "Proxy mirror",
                characterId: nil
            ),
            data: data
        )
    }

    private static func prepareMap(in root: GameRoot) async throws -> UUID {
        try await MockRoot.importTestData(into: root.adventureRoot)
        root.adventureRoot.startGame()
        let mapId = try #require(root.mapRoot.itemController.itemDataModel.items.first)
        _ = await root.mapRoot.gameController.setCurrent(itemId: mapId)
        return mapId
    }

    private static func makeBase() async throws -> (
        root: GameRoot,
        directMasterSpy: MasterNetworkControllableMock,
        directPlayerSpy: PlayerStoreAbstractionMock,
        proxyMasterSpy: MasterNetworkControllableMock,
        playerId: UUID,
        proxyPlayerId: UUID,
        playerName: String,
        masterId: UUID
    ) {
        let root = try await MockRoot.createGameRoot()
        try await MockRoot.resetTestData(for: root.adventureRoot)
        try await MockRoot.resetGameController(for: root)

        let directMasterSpy = MasterNetworkControllableMock()
        let directPlayerSpy = PlayerStoreAbstractionMock()
        let proxyMasterSpy = MasterNetworkControllableMock()
        root.networkStore = GameNetworkController(
            name: "Map direct routing",
            proxy: false,
            masterBuilder: { _, _ in directMasterSpy },
            playerBuilder: { _, _ in directPlayerSpy }
        )
        root.networkProxyStore = GameNetworkController(
            name: "Map proxy routing",
            proxy: true,
            masterBuilder: { _, _ in proxyMasterSpy },
            playerBuilder: { _, _ in PlayerStoreAbstractionMock() }
        )
        return (
            root: root,
            directMasterSpy: directMasterSpy,
            directPlayerSpy: directPlayerSpy,
            proxyMasterSpy: proxyMasterSpy,
            playerId: UUID(),
            proxyPlayerId: UUID(),
            playerName: "Map player",
            masterId: UUID()
        )
    }
}

private func differentVersion(from version: Int) -> Int {
    version == .max ? version - 1 : version + 1
}

private func unavailableFileUrl(
    preserving fileUrl: FileUrl,
    contentHash: String,
    path: String
) -> FileUrl {
    FileUrl(
        fileId: fileUrl.fileId,
        url: URL(filePath: path),
        location: fileUrl.location,
        module: fileUrl.module,
        relativeUrl: nil,
        contentHash: contentHash
    )
}
#endif

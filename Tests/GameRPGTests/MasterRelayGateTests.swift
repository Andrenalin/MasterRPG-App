// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import DiceRPG
import Foundation
import simd
import Testing

@testable import GameRPG
@testable import SpaceRPG

/// What one player sends for the whole group reaches the others only through the game master, and only when the game master
/// lets it: the real `MasterController` decides, on the local network and on SharePlay.
@Suite("Game master relay gate")
@MainActor
struct MasterRelayGateTests {
    enum Transport: CaseIterable, Sendable {
        case localNetwork
        case sharePlay
    }

    private struct Table {
        let root: GameRoot
        let master: MasterController
        let network: MasterNetworkControllableMock
        let controller: GameNetworkController
        let masterId: UUID
        let playerId = UUID()
        let connectionId = UUID()

        /// Sends `message` as a player does and returns how many times it went on to the others.
        func relays(_ message: GameNetworkModel, on transport: Transport) async -> Int {
            let before = network.calledSendResponseAll + network.calledSendResponseExcept
            switch transport {
            case .localNetwork:
                await controller.masterReceived(data: message.encodeData(), for: connectionId)
            case .sharePlay:
                await controller.routeSharePlayUpdate(message, id: connectionId)
            }
            return network.calledSendResponseAll + network.calledSendResponseExcept - before
        }

        func event(counter: Int, subType: RPGMessageActionType = .generic, data: NetworkCodableDataType) -> GameNetworkModel {
            GameNetworkModel(
                counter: counter, proxyCounter: 0, type: .update, subType: subType, masterId: masterId,
                sender: GameSenderModel(id: playerId, role: .player, name: "Roller", characterId: nil), data: data
            )
        }

        func roll(counter: Int, sum: Int = 4) -> GameNetworkModel {
            let dice = DiceSnapshot(id: UUID(), name: "d6", dice: [], modifier: 0)
            let result = DiceResultModel(diceModel: dice, result: .rolled, values: "4", sum: sum, checked: false, timeStamp: Date())
            return event(counter: counter, data: NetworkCodableDataType(id: UUID(), type: .dice, version: 0, data: result.encodeData()))
        }
    }

    private func table(dicePlayers: Bool = true) async throws -> Table {
        let network = MasterNetworkControllableMock()
        let controller = GameNetworkController(
            name: "Relay", proxy: false,
            masterBuilder: { _, _ in network },
            playerBuilder: { _, _ in PlayerStoreAbstractionMock() }
        )
        let root = try await MockRoot.createGameRoot()
        try await MockRoot.resetGameController(for: root)
        root.networkStore = controller
        let masterId = UUID()
        root.gameModel.reset(gameConfig: GameConfigModel(
            id: masterId, state: .started, master: MasterGameModel(id: masterId, type: .master, name: "Master")
        ))
        root.gameModel.gameControl.features.dicePlayers = dicePlayers
        let master = MasterController(root: root, asProxy: false)
        return Table(root: root, master: master, network: network, controller: controller, masterId: masterId)
    }

    @Test("A plausible roll goes on, once", arguments: Transport.allCases)
    func rollIsRelayedOnce(transport: Transport) async throws {
        let table = try await table()
        let roll = table.roll(counter: 1)

        #expect(await table.relays(roll, on: transport) == 1)
        #expect(await table.relays(roll, on: transport) == 0, "a second copy")
        #expect(await table.relays(table.roll(counter: 2), on: transport) == 1)
        withExtendedLifetime((table.root, table.master)) {}
    }

    @Test("A roll is held back when players may not roll, or when it cannot be true", arguments: Transport.allCases)
    func refusedRolls(transport: Transport) async throws {
        let off = try await table(dicePlayers: false)
        #expect(await off.relays(off.roll(counter: 1), on: transport) == 0)

        let on = try await table()
        #expect(await on.relays(on.roll(counter: 1, sum: Int.max), on: transport) == 0)
        withExtendedLifetime((off.root, off.master, on.root, on.master)) {}
    }

    @Test("A Space is moved on the others only when it is the one shown and the move is sound", arguments: Transport.allCases)
    func spaceTransforms(transport: Transport) async throws {
        let table = try await table()
        let shown = UUID()
        table.root.spaceRoot.itemController.replace(model: SpaceModel.empty(shown), isInsert: true)
        _ = await table.root.spaceRoot.gameControllable.setCurrent(itemId: shown)
        try #require(table.root.spaceRoot.gameControllable.gameModel.currentItemId == shown)
        func move(_ counter: Int, itemId: UUID, payload: Data?) -> GameNetworkModel {
            table.event(counter: counter, subType: .spaceTransform, data: NetworkCodableDataType(id: itemId, type: .space, version: 0, data: payload))
        }
        let sound = SpaceTransformModel(position: .zero, scale: .one, rotation: SIMD4(0, 0, 0, 1)).encodeData()

        #expect(await table.relays(move(1, itemId: UUID(), payload: sound), on: transport) == 0, "another Space")
        #expect(await table.relays(move(2, itemId: shown, payload: Data("junk".utf8)), on: transport) == 0, "no transform")
        #expect(await table.relays(move(3, itemId: shown, payload: sound), on: transport) == 1)
        withExtendedLifetime((table.root, table.master)) {}
    }
}
#endif

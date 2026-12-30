// @copyright André Trettin

#if canImport(Testing)
import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
@testable import GameRPG

/// Starting a Solo Game with the host's own Character, and the pin that start adds for the host.
@MainActor
@Suite("Solo Game start", .serialized)
struct SoloGameStartTests {
    /// An adventure with a two-scene story, a character, and both selected.
    private func makeRoot(hasStory: Bool = true) async throws -> (root: GameRoot, adventureId: UUID, characterId: UUID) {
        let root = try await MockRoot.createGameRoot()
        // No listener is advertised on the developer's or the build server's network.
        root.networkStore = GameNetworkController(
            name: "Master", proxy: false,
            masterBuilder: { _, _ in MasterNetworkControllableMock() }, playerBuilder: { _, _ in PlayerStoreAbstractionMock() }
        )
        root.networkProxyStore = GameNetworkController(
            name: "Proxy", proxy: true,
            masterBuilder: { _, _ in MasterNetworkControllableMock() }, playerBuilder: { _, _ in PlayerStoreAbstractionMock() }
        )
        let adventureId = UUID(), endId = UUID()
        let link = LinkBuilder.markdown(name: "Go", module: .adventure, itemId: adventureId, entryId: endId)
        let entries = [
            AdventureEntryModel(id: UUID(), name: "Start", content: hasStory ? "→ \(link)" : "No choice here."),
            AdventureEntryModel(id: endId, name: "End", content: "Done.")
        ]
        root.adventureRoot.itemController.replace(model: AdventureModel(id: adventureId, name: "Solo", entries: entries), isInsert: true)
        let characterId = UUID()
        root.gameModel.selectedAdventure = adventureId
        root.gameModel.selectedCharacter = characterId
        return (root, adventureId, characterId)
    }

    private func savedPlayers(of adventureId: UUID, in root: GameRoot) -> [TablePlayerModel] {
        root.adventureRoot.adventureGameControllable.tablePlayers(for: adventureId)
    }

    @Test("A started Solo Game gives the host a pin, which is never saved to the adventure")
    func startAddsHostPinWithoutSavingIt() async throws {
        let (root, adventureId, characterId) = try await makeRoot()

        let started = await root.startCoMaster(adventureId: adventureId)

        #expect(started)
        #expect(root.gameModel.gameConfig.state == .started)
        let coMaster = try #require(root.gameModel.coMaster)
        let hostId = try #require(coMaster.hostTablePlayerId)
        #expect(root.gameModel.tablePlayers.map(\.characterId) == [characterId])
        #expect(root.gameModel.tablePlayers.map(\.id) == [hostId])

        let companion = TablePlayerModel(characterId: UUID())
        root.updateTablePlayers(root.gameModel.tablePlayers + [companion])

        #expect(savedPlayers(of: adventureId, in: root) == [companion])
        #expect(root.gameModel.tablePlayers.count == 2, "the game keeps the host")
        await root.stopGame()
    }

    @Test("An adventure without a story starts no Solo Game")
    func failedStart() async throws {
        let (root, adventureId, _) = try await makeRoot(hasStory: false)

        let started = await root.startCoMaster(adventureId: adventureId)

        #expect(!started)
        #expect(root.gameModel.coMaster == nil)
        #expect(root.gameModel.gameConfig.state == .stopped)
        #expect(root.gameModel.tablePlayers.isEmpty)
    }

    @Test("A Solo Game started while the last game is still torn down stays a Solo Game")
    func startDuringTeardown() async throws {
        let (root, adventureId, _) = try await makeRoot()
        await root.startMaster()
        let stop = Task { await root.stopGame() }
        // The game is off, but its connections are still closing.
        while root.gameModel.gameConfig.state != .stopped { await Task.yield() }

        let started = await root.startCoMaster(adventureId: adventureId)
        await stop.value

        #expect(started)
        #expect(root.gameModel.coMaster != nil)
        await root.stopGame()
    }

    @Test("Restart starts a new game at the beginning, with one host pin")
    func restart() async throws {
        let (root, adventureId, characterId) = try await makeRoot()
        #expect(await root.startCoMaster(adventureId: adventureId))
        let first = try #require(root.gameModel.coMaster)

        let restarted = await root.restartCoMaster()

        #expect(restarted)
        let second = try #require(root.gameModel.coMaster)
        #expect(second !== first)
        #expect(!second.isWorking)
        #expect(root.gameModel.gameConfig.state == .started)
        #expect(root.gameModel.tablePlayers.map(\.characterId) == [characterId])
        #expect(savedPlayers(of: adventureId, in: root).isEmpty)
        await root.stopGame()
    }
}
#endif

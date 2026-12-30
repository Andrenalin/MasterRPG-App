// @copyright André Trettin

#if canImport(Testing) && os(iOS)
import CoreRPG
import Foundation
import Testing

@testable import AdventureRPG
@testable import GameRPG
@testable import MapRPG

/// The table on an external display is seen by everyone in the room: wrong wiring shows them the game master's fog and
/// hidden pins.
@MainActor
@Suite("External display table", .tags(.table3D))
struct GameTableExternalDisplayTests {
    /// A game root whose running game is this device's own, as game master.
    private func makeMasterRoot() async throws -> GameRoot {
        let root = try await MockRoot.createGameRoot()
        var config = root.gameModel.gameConfig
        config.id = config.master.id
        root.gameModel.gameConfig = config
        return root
    }

    private func makeTable(of root: GameRoot) -> GameTableModel {
        GameTableModel(mapRoot: root.mapRoot, photoRoot: root.photoRoot)
    }

    @Test("The game master's table is the game's table and draws the master's view")
    func masterTable() async throws {
        let root = try await makeMasterRoot()
        let table = makeTable(of: root)

        table.joinGame(of: root, isExternalDisplay: false)

        #expect(table.isGameMaster)
        #expect(table.renderIsGameMaster)
        #expect(table.playerPinId == nil)
        #expect(table.networkActions != nil)
        #expect(root.gameModel.gameTableModel === table)
    }

    @Test("A player's table draws the players' view and knows its own pin")
    func playerTable() async throws {
        let root = try await MockRoot.createGameRoot()
        var config = root.gameModel.gameConfig
        config.id = UUID()
        root.gameModel.gameConfig = config
        let table = makeTable(of: root)

        table.joinGame(of: root, isExternalDisplay: false)

        #expect(!table.isGameMaster)
        #expect(!table.renderIsGameMaster)
        #expect(table.playerPinId == config.id)
    }

    @Test("The external display of the game master's device shows the players' view and stays out of the game")
    func externalTable() async throws {
        let root = try await makeMasterRoot()
        let gameTable = makeTable(of: root)
        gameTable.joinGame(of: root, isExternalDisplay: false)
        let external = makeTable(of: root)

        external.joinGame(of: root, isExternalDisplay: true)

        #expect(!external.isGameMaster)
        #expect(!external.renderIsGameMaster)
        #expect(external.networkActions == nil)
        #expect(root.gameModel.gameTableModel === gameTable)
    }

    @Test("A Solo Game's table draws the players' view and leaves the game master's lens alone")
    func soloTable() async throws {
        let root = try await makeMasterRoot()
        let adventureId = UUID(), endId = UUID()
        let link = LinkBuilder.markdown(name: "Go", module: .adventure, itemId: adventureId, entryId: endId)
        let tree = try #require(CoMasterTree(title: "T", entries: [
            AdventureEntryModel(id: UUID(), name: "Start", content: "→ \(link)"),
            AdventureEntryModel(id: endId, name: "End", content: "Done.")
        ]))
        root.gameModel.coMaster = CoMasterGameModel(tree: tree, adventureId: adventureId)
        let lens = root.mapRoot.rootModel.gameDisplayMode
        let table = makeTable(of: root)

        table.joinGame(of: root, isExternalDisplay: false)

        #expect(table.solo != nil)
        #expect(table.displayMode == .player)
        #expect(!table.renderIsGameMaster)
        #expect(root.mapRoot.rootModel.gameDisplayMode == lens)
    }

    @Test("The pin size is part of what the external display follows")
    func followsThePinSize() throws {
        let map = MapModel(id: MapModel.previewId, name: "Shared", width: 600, height: 400)
        let mapRoot = MapRootModel.previewFixture(models: [map])
        let liveMap = try #require(mapRoot.mapGameControllable.gameModel.itemData[map.id] as? MapModel)
        let table = GameTableModel(mapRoot: mapRoot, photoRoot: mapRoot.photoRoot)
        table.currentMapId = map.id
        let before = table.externalDisplayState()

        liveMap.pinScale = 2

        #expect(table.externalDisplayState() != before)
    }

    @Test("The external display follows the map and never shows a hidden pin")
    func followsTheMap() async throws {
        let map = MapModel(id: MapModel.previewId, name: "Shared", width: 600, height: 400)
        let mapRoot = MapRootModel.previewFixture(models: [map])
        let liveMap = try #require(mapRoot.mapGameControllable.gameModel.itemData[map.id] as? MapModel)
        let table = GameTableModel(mapRoot: mapRoot, photoRoot: mapRoot.photoRoot)
        table.currentMapId = map.id
        table.isGameMaster = false
        let following = Task { await table.followGameMap() }
        defer { following.cancel() }
        let ambush = MapPinModel(id: UUID(), name: "Ambush", location: CGPoint(x: 50, y: 50), isShown: false)
        let guide = MapPinModel(id: UUID(), name: "Guide", location: CGPoint(x: 80, y: 80), isShown: true)

        liveMap.mapPins = [ambush, guide]
        // The following task may not have taken its first state yet, so the map keeps changing until it reacts.
        let followed = await awaitCondition {
            liveMap.mapPins[1].location.x += 1
            await Task.yield()
            return table.setup.pinPawns.contains { $0.pinId == guide.id }
        }

        #expect(followed)
        #expect(!table.setup.pinPawns.contains { $0.pinId == ambush.id })
    }
}
#endif

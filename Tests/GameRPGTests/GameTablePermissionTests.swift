// @copyright André Trettin

#if (os(iOS) || os(macOS) || os(visionOS)) && canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import simd
#if os(visionOS)
import TabletopKit
#endif
import Testing

@testable import GameRPG
@testable import MapRPG

/// The actions of the 3D table that reach the players or check who may do them, as the game master and as a player.
@MainActor
@Suite("3D table permissions", .tags(.table3D))
struct GameTablePermissionTests {
    @MainActor
    private final class Network {
        private(set) var sent: [(data: NetworkCodableDataType, action: RPGMessageActionType)] = []
        private(set) var updates: [NetworkCodableDataType] = []

        lazy var actions = NetworkActions(
            shareId: { _ in },
            send: { [weak self] in self?.updates.append($0) },
            game: { [weak self] data, action, _ in self?.sent.append((data, action)) }
        )
    }

    private struct Table {
        let game: GameTableModel
        let map: MapModel
        let network: Network
    }

    private static func makeTable(_ entries: [MapEntryModel], pins: [MapPinModel] = [], isGameMaster: Bool) throws -> Table {
        let stored = MapModel(id: MapModel.previewId, name: "Table", entries: entries, width: 600, height: 400, mapPins: pins, pixelsPerMeter: 40)
        let mapRoot = MapRootModel.previewFixture(models: [stored])
        let live = try #require(mapRoot.mapGameControllable.gameModel.itemData[stored.id] as? MapModel)
        let game = GameTableModel(mapRoot: mapRoot, photoRoot: mapRoot.photoRoot)
        let network = Network()
        game.currentMapId = stored.id
        game.isGameMaster = isGameMaster
        game.isStreaming = true
        game.networkActions = network.actions
        return Table(game: game, map: live, network: network)
    }

    private static func square(_ x: CGFloat, _ y: CGFloat, _ side: CGFloat) -> [CGPoint] {
        [
            CGPoint(x: x - side / 2, y: y - side / 2), CGPoint(x: x + side / 2, y: y - side / 2),
            CGPoint(x: x + side / 2, y: y + side / 2), CGPoint(x: x - side / 2, y: y + side / 2)
        ]
    }

    private static func room(isShown: Bool = true) -> MapEntryModel {
        MapEntryModel(id: UUID(), name: "Room", content: "", coordinates: square(150, 150, 200), isShown: isShown)
    }

    private static func door() -> MapEntryModel {
        MapEntryModel(id: UUID(), name: "", content: "", coordinates: square(250, 150, 30), roomType: .door)
    }

    private static func candle() -> MapEntryModel {
        MapEntryModel(
            id: UUID(), name: "Candle", content: "", coordinates: square(100, 100, 16), roomType: .furniture, furnitureKind: .candle
        )
    }

    @Test("Only the game master drops pins on the table, and the players get them")
    func dropPins() throws {
        // A Character dragged onto the board.
        let item = ItemRowModel(itemId: UUID(), typeId: .value)

        let player = try Self.makeTable([Self.room()], isGameMaster: false)
        #expect(!player.game.dropPins([item], at: .zero))
        #expect(player.map.mapPins.isEmpty)
        #expect(player.network.sent.isEmpty)

        let master = try Self.makeTable([Self.room()], isGameMaster: true)
        #expect(master.game.dropPins([item], at: .zero))
        #expect(master.map.mapPins.contains { $0.characterId == item.itemId })
        #expect(master.network.sent.contains { $0.action == .mapState && $0.data.id == master.map.id })
    }

    @Test("Only the game master turns the hex grid on, and the new entries go out before the state")
    func hexGrid() async throws {
        let player = try Self.makeTable([Self.room()], isGameMaster: false)
        player.game.toggleHexMap()
        #expect(!player.game.isHexMap)
        #expect(player.map.entries.count == 1)

        let master = try Self.makeTable([Self.room()], isGameMaster: true)
        master.game.toggleHexMap()
        #expect(master.game.isHexMap)
        #expect(master.map.entries.count > 1)
        #expect(await awaitCondition { master.network.sent.contains { $0.action == .mapState } })
        #expect(!master.network.updates.isEmpty || master.network.sent.first?.action != .mapState, "the content goes first")
    }

    @Test("A door is opened by the game master only")
    func door() async throws {
        let door = Self.door()

        let player = try Self.makeTable([Self.room(), door], isGameMaster: false)
        await player.game.toggleDoor(door.id)
        #expect(player.map.entries.first { $0.id == door.id }?.isShown == false)
        #expect(player.network.sent.isEmpty)

        let master = try Self.makeTable([Self.room(), door], isGameMaster: true)
        await master.game.toggleDoor(door.id)
        #expect(master.map.entries.first { $0.id == door.id }?.isShown == true)
        #expect(master.network.sent.map(\.action) == [.mapState])
    }

    @Test("A player asks for a light next to the own pin; the table does not switch it itself")
    func lightRequest() async throws {
        let candle = Self.candle()
        let pin = MapPinModel(id: UUID(), name: "Player", location: CGPoint(x: 120, y: 100), isPlayer: true)
        let player = try Self.makeTable([Self.room(), candle], pins: [pin], isGameMaster: false)
        player.map.setFlashlight(true)

        // A player whose pin the table does not know cannot ask.
        await player.game.lightTapped(candle.id)
        #expect(player.network.sent.isEmpty)

        player.game.playerPinId = pin.id
        await player.game.lightTapped(candle.id)

        let request = try #require(player.network.sent.first)
        #expect(request.action == .mapState)
        let payload = try JSONDecoder().decode(MapLightSwitch.self, from: try #require(request.data.data))
        #expect(payload.entryId == candle.id)
        #expect(payload.pinId == pin.id)
        #expect(player.map.entries.first { $0.id == candle.id }?.isBurning == candle.isBurning)
    }

    @Test("The game master looking through the players' eyes switches nothing")
    func lightInPlayerLens() async throws {
        let candle = Self.candle()
        let master = try Self.makeTable([Self.room(), candle], isGameMaster: true)
        master.map.setFlashlight(true)
        master.game.displayMode = .player

        await master.game.lightTapped(candle.id)

        #expect(master.map.entries.first { $0.id == candle.id }?.isBurning == candle.isBurning)
        #expect(master.network.sent.isEmpty)
    }

#if os(visionOS)
    @Test("Nobody handles the guest seat's dice; a player without a seat handles none")
    func dieControl() throws {
        let master = try Self.makeTable([], isGameMaster: true)
        let player = try Self.makeTable([], isGameMaster: false)
        func die(_ table: Table, seat: TableSeatIdentifier) throws -> EquipmentIdentifier {
            try #require(table.game.setup.dieIds(.d6, seat: seat)?.first)
        }
        let seat = try #require(master.game.setup.seats.first { $0.id != PlayerSeat.guestSeat }?.id)

        #expect(master.game.canControlDie(try die(master, seat: seat)))
        #expect(!master.game.canControlDie(try die(master, seat: PlayerSeat.guestSeat)))
        #expect(!player.game.canControlDie(try die(player, seat: seat)))
        #expect(!player.game.canControlDie(try die(player, seat: PlayerSeat.guestSeat)))
    }
#endif

    @Test("Furniture in a room that is still closed does not stand on a player's table")
    func hiddenFurniture() {
        let open = Self.candle()
        let closedRoom = MapEntryModel(id: UUID(), name: "Vault", content: "", coordinates: Self.square(450, 150, 200))
        let hidden = MapEntryModel(
            id: UUID(), name: "Chest", content: "", coordinates: Self.square(450, 150, 16), roomType: .furniture, furnitureKind: .candle
        )
        let map = MapModel(id: UUID(), name: "House", entries: [Self.room(), open, closedRoom, hidden], width: 600, height: 400)

        let player = TableStructureVisibility(mapModel: map, isGameMaster: false, viewers: nil)
        #expect(player.isRevealed(open))
        #expect(!player.isRevealed(hidden))

        let master = TableStructureVisibility(mapModel: map, isGameMaster: true, viewers: nil)
        #expect(master.isRevealed(hidden))
    }
}
#endif

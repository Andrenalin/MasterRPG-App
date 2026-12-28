// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import CharacterRPG
@testable import MapRPG

@Suite("Party pin")
@MainActor
struct PartyPinTests {
    private struct Party {
        let root: MapRootModel
        let mapId: UUID
        let players: [PlayerGameModel]

        @MainActor var map: MapModel { root.gameController.gameItem(for: mapId) }
        @MainActor var pins: [MapPinModel] { map.mapPins.filter(\.isPlayer) }
        @MainActor var spots: Set<[CGFloat]> { Set(pins.map { [$0.location.x, $0.location.y] }) }
    }

    /// A game map of `category` with two players on it.
    private func party(on category: ItemListCategory = .landscape) async throws -> Party {
        let root = try await MockRoot.emptyRoot()
        let map = MapModel(id: UUID(), name: "Land", category: category)
        root.itemController.replace(model: map, isInsert: true)
        root.gameController.setGame(item: map.copy(), itemId: map.id)
        let players = ["Anna", "Ben"].map { name in
            let characterId = UUID()
            root.characterRoot.itemController.replace(model: ValueModel(id: characterId, name: name), isInsert: true)
            return PlayerGameModel(id: UUID(), type: .player, name: name, characterId: characterId)
        }
        root.gameController.resetPlayerPins(for: players)
        root.gameController.synchronizePlayerPins(for: map.id)
        return Party(root: root, mapId: map.id, players: players)
    }

    @Test func aLandscapeGroupsItsPlayersAndOtherMapsDoNot() async throws {
        let landscape = try await party()
        #expect(landscape.map.isPartyGrouped)
        #expect(landscape.pins.count == 2)
        #expect(landscape.spots.count == 1)

        let dungeon = try await party(on: .dungeon)
        #expect(!dungeon.map.isPartyGrouped)
        #expect(dungeon.spots.count == 2)
    }

    @Test func movingOnePinMovesTheParty() async throws {
        let party = try await party()
        let spot = CGPoint(x: 300, y: 200)

        #expect(party.root.gameController.movePin(itemId: party.mapId, pinId: party.players[1].id, location: spot))

        #expect(party.pins.map(\.location) == [spot, spot])
    }

    @Test func aPlayersMoveFromTheNetworkTakesThePartyAlong() async throws {
        let party = try await party()
        var moved = try #require(party.pins.first { $0.id == party.players[1].id })
        moved.location = CGPoint(x: 420, y: 130)
        moved.timeInterval += 0.001

        #expect(party.root.gameController.updatePin(itemId: party.mapId, data: moved.encodeData(), playerId: moved.id))

        #expect(party.pins.map(\.location) == [moved.location, moved.location])
    }

    @Test func aLatePlayerJoinsThePartyWhereItStands() async throws {
        let party = try await party()
        let spot = CGPoint(x: 640, y: 480)
        _ = party.root.gameController.movePin(itemId: party.mapId, pinId: party.players[0].id, location: spot)
        let characterId = UUID()
        party.root.characterRoot.itemController.replace(model: ValueModel(id: characterId, name: "Cara"), isInsert: true)
        let late = PlayerGameModel(id: UUID(), type: .player, name: "Cara", characterId: characterId)

        party.root.gameController.resetPlayerPins(for: party.players + [late])
        party.root.gameController.synchronizePlayerPins(for: party.mapId)

        #expect(party.pins.map(\.location) == [spot, spot, spot])
    }

    @Test func theGameMasterSplitsAndGroupsTheParty() async throws {
        let party = try await party()
        let sut = party.root.gameController

        #expect(sut.setPartyGrouped(itemId: party.mapId, isGrouped: false))
        #expect(party.spots.count == 2)
        // Split pins move on their own.
        _ = sut.movePin(itemId: party.mapId, pinId: party.players[0].id, location: CGPoint(x: 100, y: 100))
        #expect(party.spots.count == 2)

        #expect(sut.setPartyGrouped(itemId: party.mapId, isGrouped: true))
        #expect(party.spots.count == 1)
        #expect(!sut.setPartyGrouped(itemId: party.mapId, isGrouped: true))
    }

    @Test func theChoiceTravelsWithTheMap() async throws {
        let party = try await party()
        let before = MapUpdatePayload.contentVersion(of: party.map)
        _ = party.root.gameController.setPartyGrouped(itemId: party.mapId, isGrouped: false)

        #expect(MapUpdatePayload.contentVersion(of: party.map) != before)
        let decoded = try JSONDecoder().decode(MapModel.self, from: JSONEncoder().encode(party.map))
        #expect(!decoded.isPartyGrouped)
    }

    /// A row of hex cells, 100 wide, of which those at `open` were discovered.
    private func row(open: Set<Int>, category: ItemListCategory = .landscape) -> MapModel {
        let cells = (0..<6).map { index in
            let x = CGFloat(index) * 100
            return MapEntryModel(
                id: UUID(), name: "\(index)", content: "",
                coordinates: [CGPoint(x: x, y: 0), CGPoint(x: x + 100, y: 0), CGPoint(x: x + 100, y: 100), CGPoint(x: x, y: 100)],
                isHexGrid: true, isShown: open.contains(index)
            )
        }
        return MapModel(id: UUID(), name: "Land", category: category, entries: cells, width: 600, height: 100)
    }

    @Test(arguments: [
        // Over open ground in one move, to the very spot.
        (open: Set(0...5), start: 50, target: 530, end: 530),
        // A neighbor never discovered is reached.
        (open: Set([0]), start: 50, target: 130, end: 130),
        // Further into the unknown: one cell only.
        (open: Set([0]), start: 50, target: 530, end: 150),
        // The open ground is crossed as far as it goes.
        (open: Set(0...3), start: 50, target: 530, end: 350),
        // Back over open ground.
        (open: Set(0...3), start: 350, target: 20, end: 20),
        // An open cell beyond the unknown is a known place.
        (open: Set([0, 4]), start: 50, target: 430, end: 430)
    ])
    func thePartyGetsOneCellIntoTheUnknown(open: Set<Int>, start: Int, target: Int, end: Int) {
        let map = row(open: open)

        let destination = map.partyDestination(from: CGPoint(x: start, y: 50), toward: CGPoint(x: target, y: 50))

        #expect(destination == CGPoint(x: end, y: 50))
    }

    @Test func aSplitPartyAndOtherMapsMoveFreely() {
        let start = CGPoint(x: 50, y: 50)
        let target = CGPoint(x: 530, y: 50)
        let split = row(open: [0])
        split.groupsPlayerPins = false

        #expect(split.partyDestination(from: start, toward: target) == target)
        #expect(row(open: [0], category: .dungeon).partyDestination(from: start, toward: target) == target)
    }

    @Test func theSamePinStandsForThePartyAndAPlayerMovesTheirOwn() throws {
        let first = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        let second = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000002"))
        var pins = [second, first].map { MapPinModel(id: $0, name: "Hero", isPlayer: true, players: [$0]) }

        #expect(MapPinModel.partyPin(of: pins, controlledBy: nil, includesHidden: false)?.id == first)
        #expect(MapPinModel.partyPin(of: pins, controlledBy: second, includesHidden: false)?.id == second)
        pins[1].isShown = false
        #expect(MapPinModel.partyPin(of: pins, controlledBy: nil, includesHidden: false)?.id == second)
    }
}
#endif

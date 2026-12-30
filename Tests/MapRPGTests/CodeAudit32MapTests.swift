// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import MapRPG

/// CODE_AUDIT_32 §5.23–§5.32: atlas import, maps opened from a map, merging and duplicating.
@Suite("Code audit 32: maps opened from a map")
@MainActor
struct CodeAudit32MapTests {
    private static let pictureStore = MapRootModel.GeneratedPictureStore(add: { _, _ in UUID() }, remove: { _ in })

    private static func landscape(in root: MapRootModel, seed: UInt64 = 3) async throws -> MapModel {
        var settings = MapLandscapeSettings()
        settings.kind = .hills
        settings.size = .medium
        settings.seed = seed
        let landscape = MapLandscapeBuilder.build(settings)
        let texts = MapLandscapeModel.tableTexts(for: landscape, typed: "", code: "en")
        let saved = await root.saveLandscapeMap(
            landscape, name: "Land", description: "", places: texts.places, languageCode: "en",
            placement: MapLandscapePlacement(), pictureStore: pictureStore
        )
        let id = try #require(saved)
        return try #require(root.itemController.itemSync(for: id))
    }

    /// A picture turned by a quarter has its sides swapped, and what was on the left is at the top.
    @Test("An overview picture is turned as its map shows it")
    func turnsPictures() async throws {
        let context = try #require(CGContext(
            data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        let image = try #require(context.makeImage())

        let turned = try #require(await MapPicturePixels.turned(image, degrees: 90))
        let pixels = try #require(MapPicturePixels(image: turned, degrees: 0, maximumSide: 100))

        #expect(turned.width == 20)
        #expect(turned.height == 40)
        #expect(pixels.bytes[(5 * 20 + 10) * 4] > 200)
        #expect(pixels.bytes[(35 * 20 + 10) * 4] < 50)
    }

    @Test("A village whose room was deleted is not built again, and takes no other village's name")
    func leavesDeletedVillagesOut() async throws {
        let root = MapRootModel.previewFixture(models: [])
        let map = try await Self.landscape(in: root)
        let villages = try #require(map.generation?.landscape?.villages)
        let deleted = try #require(villages.first)
        map.entries.removeAll { $0.id == deleted.entryId }
        let everything = CGRect(x: 0, y: 0, width: 1, height: 1)

        let found = MapDrilldownSources.villages(on: map, in: everything)
        let shared = MapDrilldownSources.sharedVillages(frame: everything, on: map)

        #expect(!found.contains { $0.entryId == deleted.entryId })
        #expect(found.count == villages.count - 1)
        #expect(shared.map(\.anchorId) == found.map(\.anchorId))
    }

    @Test("A linked map in the trash is offered to be made again, under another id")
    func forgetsTrashedMaps() async throws {
        let root = MapRootModel.previewFixture(models: [])
        let map = try await Self.landscape(in: root)
        let cell = try #require(map.entries.first {
            $0.isHexGrid && MapDrilldown.targets(for: $0.id, on: map).count == 1
        })
        let targets = MapDrilldown.targets(for: cell.id, on: map)
        let derived = MapDrilldown.mapId(of: targets[0], on: map)
        let trashed = MapModel(id: derived, name: "Old", description: "", degrees: 0)
        trashed.displayState = DisplayStateMask.totalHidden.rawValue
        root.itemController.replace(model: trashed, isInsert: true, forceSave: true)
        let model = MapDrilldownModel(root: root)

        #expect(await !model.exists(derived))
        await model.makeOffer(targets, entryId: cell.id, of: map)

        let choice = try #require(model.offer?.choices.first)
        #expect(!choice.exists)
        #expect(choice.needsLink)
        #expect(choice.mapId != derived)
    }

    @Test("Going on to a neighbour and back keeps the way back to where it began")
    func keepsTheWayBack() {
        let root = MapRootModel.previewFixture(models: [])
        let model = MapDrilldownModel(root: root)
        let region = UUID(), west = UUID(), east = UUID()

        model.went(.init(mapId: west), from: region)
        model.went(.init(mapId: east), from: west)
        model.went(.init(mapId: west), from: east)

        #expect(root.wayBack[west] == region)
        #expect(root.wayBack[east] == west)
    }

    @Test("Nothing is placed on a map that was linked to a frame by hand")
    func nestsOnlyOnCoveredGround() {
        let mapId = UUID()
        let town = MapPictureAtlasTests.picture("Town", CGRect(x: 0.6, y: 0.4, width: 0.05, height: 0.05))
        let region = MapAtlasRegion(
            mapId: mapId, name: "Country", rect: CGRect(x: 0.5, y: 0.3, width: 0.4, height: 0.3), canHoldMaps: false
        )

        let steps = MapPictureAtlas.steps(for: MapPictureAtlas.entries(for: [town], existing: [region]), existing: [region])

        #expect(steps.first?.parent == .overview)
    }

    @Test("Of two copies of a record, the one changed last has the frames and links, so a removed frame stays removed")
    func mergesChangedRecords() {
        let frame = MapAreaFrame(rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.5))
        let linked = UUID(), parent = UUID()
        var drawn = MapGeneratorRecord(parentMapId: parent, links: [frame.spot: linked], areas: [frame])
        drawn.editedAt = Date(timeIntervalSince1970: 200)
        let stale = MapGeneratorRecord(parentMapId: parent)

        // A frame drawn on the other device survives the older record of this one.
        #expect(drawn.merged(local: stale).areas == [frame])
        #expect(stale.merged(local: drawn).links == [frame.spot: linked])

        var removed = MapGeneratorRecord(parentMapId: parent)
        removed.editedAt = Date(timeIntervalSince1970: 300)
        #expect(drawn.merged(local: removed).areas == nil)
        #expect(removed.merged(local: drawn).areas == nil)
    }

    @Test("Two records that say nothing about their age are put together")
    func mergesUndatedRecords() {
        let first = MapAreaFrame(rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.5))
        let second = MapAreaFrame(rect: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5))
        let one = UUID(), two = UUID()
        let imported = MapGeneratorRecord(links: [first.spot: one], areas: [first])
        let local = MapGeneratorRecord(links: [second.spot: two], areas: [second])

        let merged = imported.merged(local: local)

        #expect(merged.areas?.map(\.id) == [second.id, first.id])
        #expect(merged.links == [first.spot: one, second.spot: two])
    }

    @Test("A hex lit by the flashlight shows the hidden room on it, as a hex revealed by hand does")
    func revealsRoomsUnderLitCells() throws {
        func box(_ type: MapRoomType, _ x: Double, _ y: Double, _ side: Double) -> MapEntryModel {
            MapEntryModel(
                id: UUID(), name: "", content: "",
                coordinates: [CGPoint(x: x, y: y), CGPoint(x: x + side, y: y), CGPoint(x: x + side, y: y + side), CGPoint(x: x, y: y + side)],
                roomType: type, isShown: false
            )
        }
        let cell = box(.hexGrid, 0, 0, 40), room = box(.room, 10, 10, 20)
        let player = MapPinModel(id: UUID(), name: "P", location: CGPoint(x: 20, y: 20), isPlayer: true, lightRadius: 10)
        let map = MapModel(id: UUID(), name: "M", entries: [cell, room], mapPins: [player])
        map.width = 100
        map.height = 100
        map.pixelsPerMeter = 10

        map.setFlashlight(true)
        map.exploreByLight()

        #expect(map.entries.first { $0.id == cell.id }?.isShown == true)
        #expect(map.entries.first { $0.id == room.id }?.isShown == true)
    }

    @Test("Removing the active combatant passes the turn over the pins left out")
    func removalSkipsHiddenPins() throws {
        func combatant(_ name: String, initiative: Int, isPlayer: Bool = false) -> BattleCombatant {
            let characterId = UUID()
            return BattleCombatant(
                pin: MapPinModel(id: UUID(), name: name, characterId: characterId, isPlayer: isPlayer),
                sourceCharacterId: characterId, gameCharacterId: characterId, initiative: initiative, isPlayer: isPlayer
            )
        }
        let battle = BattleRoundModel()
        let hero = combatant("Hero", initiative: 12, isPlayer: true)
        let hidden = combatant("Lurker", initiative: 10)
        let orc = combatant("Orc", initiative: 8)
        battle.begin(mapId: UUID(), players: [hero], roomCombatants: [hidden, orc], initiativeOrder: .descending)
        #expect(battle.nextRound())
        #expect(battle.activeAttackerId == hero.id)

        #expect(battle.removeCombatant(hero.id, skippingPins: [hidden.pinId]))

        #expect(battle.activeAttackerId == orc.id)
    }

    @Test("A duplicated map keeps its frames and village rooms, and they open the maps the original opens")
    func duplicatesTheRecord() async throws {
        let root = MapRootModel.previewFixture(models: [])
        let map = try await Self.landscape(in: root)
        let frame = MapAreaFrame(rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2))
        var record = try #require(map.generation)
        record.areas = [frame]
        map.generation = record

        let copy = map.duplicate()

        let copied = try #require(copy.generation)
        #expect(copied.areas == [frame])
        #expect(copied.links?[frame.spot] == MapDrilldownId.id(map.id, frame.spot))
        let villages = try #require(copied.landscape?.villages)
        #expect(villages.count == record.landscape?.villages.count)
        #expect(villages.allSatisfy { village in copy.entries.contains { $0.id == village.entryId } })
        let village = try #require(villages.first)
        let original = try #require(record.landscape?.villages.first)
        #expect(MapDrilldown.mapId(of: .village(entryId: village.entryId), on: copy)
            == MapDrilldown.mapId(of: .village(entryId: original.entryId), on: map))
    }
}
#endif

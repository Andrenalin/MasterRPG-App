// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import MapRPG

@Suite("Maps opened from a map")
@MainActor
struct MapDrilldownTests {
    private static func settings(
        _ kind: MapLandscapeKind = .hills, size: MapLandscapeSize = .small, seed: UInt64 = 3
    ) -> MapLandscapeSettings {
        var settings = MapLandscapeSettings()
        settings.kind = kind
        settings.size = size
        settings.seed = seed
        return settings
    }

    private static let pictureStore = MapRootModel.GeneratedPictureStore(add: { _, _ in UUID() }, remove: { _ in })

    private static func save(
        _ landscape: MapLandscape, in root: MapRootModel, placement: MapLandscapePlacement = MapLandscapePlacement()
    ) async throws -> MapModel {
        let texts = MapLandscapeModel.tableTexts(for: landscape, typed: "", code: "en")
        let saved = await root.saveLandscapeMap(
            landscape, name: "Land", description: "", places: texts.places, languageCode: "en", placement: placement,
            pictureStore: pictureStore
        )
        let id = try #require(saved)
        return try #require(root.itemController.itemSync(for: id))
    }

    private static func show(_ entryId: UUID, on map: MapModel) throws {
        var entries = map.entries
        let index = try #require(entries.firstIndex { $0.id == entryId })
        entries[index].isShown = true
        map.entries = entries
    }

    // MARK: - Ids and hexes

    @Test("The id of an opened map follows from the spot")
    func idsAreDerived() {
        let world = UUID()
        #expect(MapDrilldownId.area(worldId: world, column: 3, row: 4) == MapDrilldownId.area(worldId: world, column: 3, row: 4))
        #expect(MapDrilldownId.area(worldId: world, column: 3, row: 4) != MapDrilldownId.area(worldId: world, column: 4, row: 3))
        #expect(MapDrilldownId.tile(worldId: world, x: 0, y: 0) == world)
        #expect(MapDrilldownId.tile(worldId: world, x: 1, y: 0) != MapDrilldownId.tile(worldId: world, x: -1, y: 0))
        #expect(MapDrilldownId.village(anchorId: world) != MapDrilldownId.building(mapId: world, entryId: world))
    }

    @Test("Every cell of a grid, cut off or not, is read back as its column and row", arguments: MapLandscapeSize.allCases)
    func readsHexCells(size: MapLandscapeSize) {
        let settings = Self.settings(size: size)
        let cells = MapHexGridGeometry.grid(
            for: MapLandscapeSettings.hexRadius, in: CGRect(origin: .zero, size: settings.canvasSize)
        ).filter { MapHexGridGeometry.hasArea($0.coordinates) }

        for cell in cells {
            let read = MapHexCell(of: cell.coordinates, radius: MapLandscapeSettings.hexRadius)
            #expect("\(read.column) - \(read.row)" == cell.name)
        }
    }

    // MARK: - Beside

    @Test("The next map has the ground of the shared strip", arguments: [MapDirection.east, .west, .north, .south])
    func joins(direction: MapDirection) async throws {
        let root = MapRootModel.previewFixture(models: [])
        let first = MapLandscapeBuilder.build(Self.settings(.coast, size: .medium))
        let map = try await Self.save(first, in: root)
        let beside = try #require(MapDrilldownSources.beside(direction, of: map, stored: [map]))
        var settings = beside.settings
        settings.seed = 99
        let origin = MapLandscapeOrigin.beside(beside.source)
        origin.decide(&settings)
        // The answers of the landscape win over what was asked.
        #expect(settings.seed == first.settings.seed)

        let next = MapLandscapeBuilder.build(settings, inheritance: origin.inheritance(for: settings))

        let step = MapLandscapeInheritance.step(for: settings.size)
        let shift = CGPoint(x: Double(direction.offset.x) * step.width, y: Double(direction.offset.y) * step.height)
        let terrain = try #require(map.terrain)
        let canvas = next.raster.canvas
        let shared = CGRect(x: -shift.x, y: -shift.y, width: canvas.width, height: canvas.height)
        var compared = 0
        var differingWater = 0
        for index in 0..<next.raster.count {
            let point = next.raster.point(index)
            guard shared.contains(point) else { continue }
            compared += 1
            let old = CGPoint(x: point.x + shift.x, y: point.y + shift.y)
            let height = terrain.level(x: old.x / canvas.width, y: old.y / canvas.height)
            #expect(abs(Double(next.heights[index]) - height) < 0.005)
            let column = Int((old.x / canvas.width * Double(terrain.columns - 1)).rounded())
            let row = Int((old.y / canvas.height * Double(terrain.rows - 1)).rounded())
            let sample = row * terrain.columns + column
            let wasWater = first.shore[sample] < 0
            if (next.shore[index] < 0) != wasWater { differingWater += 1 }
        }
        #expect(compared > 0)
        #expect(differingWater == 0)
    }

    @Test("What the players have seen of the shared strip is seen on the next map")
    func keepsSeenHexes() async throws {
        let root = MapRootModel.previewFixture(models: [])
        let map = try await Self.save(MapLandscapeBuilder.build(Self.settings()), in: root)
        let step = MapHexCell.step(for: .small)
        // A cell of the eastern strip.
        let cell = try #require(map.entries.first {
            $0.isHexGrid && MapHexCell(of: $0.coordinates, radius: MapLandscapeSettings.hexRadius) == MapHexCell(column: step.columns + 1, row: 4)
        })
        try Self.show(cell.id, on: map)

        let beside = try #require(MapDrilldownSources.beside(.east, of: map, stored: [map]))
        #expect(beside.placement.mapId == MapDrilldown.mapId(toward: .east, from: map))
        #expect(beside.placement.shownHexes.contains(MapHexCell(column: step.columns + 1, row: 4)))
        let origin = MapLandscapeOrigin.beside(beside.source)
        let next = MapLandscapeBuilder.build(beside.settings, inheritance: origin.inheritance(for: beside.settings))
        let saved = try await Self.save(next, in: root, placement: beside.placement)

        let shown = saved.entries.filter { $0.isHexGrid && $0.isShown }
        #expect(shown.map { MapHexCell(of: $0.coordinates, radius: MapLandscapeSettings.hexRadius) } == [MapHexCell(column: 1, row: 4)])
        #expect(saved.generation?.landscape?.worldId == map.id)
        #expect(saved.generation?.landscape?.tileX == 1)
        // Back is the map it came from.
        #expect(MapDrilldown.mapId(toward: .west, from: saved) == map.id)
    }

    @Test("Players near an edge are offered the next map, and stand on the matching spot")
    func movesPlayers() async throws {
        let root = MapRootModel.previewFixture(models: [])
        let map = try await Self.save(MapLandscapeBuilder.build(Self.settings()), in: root)
        let location = CGPoint(x: map.width - 60, y: map.height / 2)
        map.mapPins = [
            MapPinModel(id: UUID(), name: "Player", location: location, isPlayer: true),
            MapPinModel(id: UUID(), name: "Monster", location: CGPoint(x: 10, y: 10))
        ]

        #expect(MapDrilldown.edgesReached(on: map) == [.east])
        let positions = MapDrilldownSources.playerPositions(on: map, toward: .east)
        #expect(positions.count == 1)
        let place = try #require(positions.values.first)
        let step = MapLandscapeInheritance.step(for: .small)
        #expect(abs(place.x * map.width - (location.x - step.width)) < 1)
        #expect(abs(place.y - 0.5) < 0.001)
    }

    // MARK: - Targets

    @Test("A hex of a region, hidden or shown, offers its area and the village on it")
    func offersTargets() async throws {
        let root = MapRootModel.previewFixture(models: [])
        let map = try await Self.save(MapLandscapeBuilder.build(Self.settings(size: .medium)), in: root)
        let village = try #require(map.generation?.landscape?.villages.first)
        let cell = try #require(map.entries.first {
            $0.isHexGrid && MapDrilldown.contains($0.coordinates, village.center)
        })
        #expect(!cell.isShown)
        let targets = MapDrilldown.targets(for: cell.id, on: map)

        #expect(targets.first == .village(entryId: village.entryId))
        #expect(targets.count == 2)
        #expect(MapDrilldown.mapId(of: targets[0], on: map) == MapDrilldownId.village(anchorId: village.anchorId))
        let settings = try #require(MapDrilldownSources.village(entryId: village.entryId, on: map))
        #expect(!settings.name.isEmpty)
        #expect(!settings.name.contains("."))
        #expect(!settings.idea.isEmpty)
    }

    @Test("A hex of a region opens a local map, whose hexes open battlefields")
    func makesAreas() async throws {
        let root = MapRootModel.previewFixture(models: [])
        let map = try await Self.save(MapLandscapeBuilder.build(Self.settings(.hills, size: .medium)), in: root)
        let river = try #require(map.generation?.landscape?.courses.first)
        let middle = river.points[river.points.count / 2]
        let cell = try #require(map.entries.first { $0.isHexGrid && MapDrilldown.contains($0.coordinates, middle) })

        let area = try #require(MapDrilldownSources.area(entryId: cell.id, on: map))
        #expect(area.settings.scale == .local)
        #expect(area.settings.kind == .hills)
        #expect(area.settings.hasRivers)
        let origin = MapLandscapeOrigin.area(area.source)
        let local = MapLandscapeBuilder.build(area.settings, inheritance: origin.inheritance(for: area.settings))
        #expect(!local.courses.isEmpty)
        #expect(local.courses.allSatisfy { $0.points.count == $0.widths.count })

        let saved = try await Self.save(local, in: root)
        let localCell = try #require(saved.entries.first { $0.isHexGrid })
        let closer = try #require(MapDrilldownSources.area(entryId: localCell.id, on: saved))
        #expect(closer.settings.scale == .battlefield)
        #expect(closer.settings.size == .small)
        let battlefield = MapLandscapeBuilder.build(
            closer.settings, inheritance: MapLandscapeOrigin.area(closer.source).inheritance(for: closer.settings)
        )
        #expect(battlefield.settlements.isEmpty)
        // A battlefield is the last step.
        let last = try await Self.save(battlefield, in: root)
        let lastCell = try #require(last.entries.first { $0.isHexGrid })
        #expect(MapDrilldown.targets(for: lastCell.id, on: last).isEmpty)
    }

    @Test("The local map of a village's hex has that village, under the same id")
    func keepsTheVillageCloser() async throws {
        let root = MapRootModel.previewFixture(models: [])
        let map = try await Self.save(MapLandscapeBuilder.build(Self.settings(size: .medium)), in: root)
        let village = try #require(map.generation?.landscape?.villages.first)
        let cell = try #require(map.entries.first {
            $0.isHexGrid && !MapDrilldownSources.sharedVillages(entryId: $0.id, on: map).isEmpty
                && MapDrilldown.contains($0.coordinates, village.center)
        })
        let area = try #require(MapDrilldownSources.area(entryId: cell.id, on: map))
        var placement = MapLandscapePlacement()
        placement.villages = MapDrilldownSources.sharedVillages(entryId: cell.id, on: map)
        let origin = MapLandscapeOrigin.area(area.source)
        let local = MapLandscapeBuilder.build(area.settings, inheritance: origin.inheritance(for: area.settings))
        #expect(local.settlements.count { $0.landmark == nil } == 1)
        #expect(origin.sharedVillages == 1)

        let saved = try await Self.save(local, in: root, placement: placement)
        let closer = try #require(saved.generation?.landscape?.villages.first)

        #expect(closer.anchorId == village.anchorId)
        #expect(MapDrilldown.mapId(of: .village(entryId: closer.entryId), on: saved) == MapDrilldownId.village(anchorId: village.anchorId))
    }

    @Test("A world shows cities and villages, and a hex of it opens a region with the city on it and places of its own")
    func opensRegionsOfAWorld() async throws {
        let root = MapRootModel.previewFixture(models: [])
        var settings = Self.settings(.coast, size: .large)
        settings.scale = .world
        let world = MapLandscapeBuilder.build(settings)
        let settled = world.settlements.filter { $0.landmark == nil }
        #expect(settled.count > 2)
        #expect(settled.first?.isTown == true)
        #expect(settled.contains { !$0.isTown })
        let map = try await Self.save(world, in: root)
        let city = try #require(map.generation?.landscape?.villages.first)
        let cell = try #require(map.entries.first {
            $0.isHexGrid && !MapDrilldownSources.sharedVillages(entryId: $0.id, on: map).isEmpty
                && MapDrilldown.contains($0.coordinates, city.center)
        })

        // The city itself is entered through the region.
        #expect(MapDrilldown.targets(for: cell.id, on: map).map { $0.entryId } == [cell.id])
        let area = try #require(MapDrilldownSources.area(entryId: cell.id, on: map))
        #expect(area.settings.scale == .region)
        let region = MapLandscapeBuilder.build(
            area.settings, inheritance: MapLandscapeOrigin.area(area.source).inheritance(for: area.settings)
        )
        #expect(region.settlements.count > 1)
        #expect(region.settlements.first?.isTown == true)
    }

    @Test("A closer map without a name of its own is named after its first place, else after the map above")
    func namesCloserMaps() {
        #expect(MapLandscapeModel.closerName(of: "Aventir", place: "Highgate", scale: .region, code: "en") == "Highgate – Region")
        #expect(MapLandscapeModel.closerName(of: "Aventir – Region", place: nil, scale: .local, code: "en") == "Aventir – Local Area")
    }

    // MARK: - Links

    @Test("A linked map opens at once, and unlinking offers to make one again")
    func linksExistingMaps() async throws {
        let root = MapRootModel.previewFixture(models: [])
        let map = try await Self.save(MapLandscapeBuilder.build(Self.settings()), in: root)
        let own = try await Self.save(MapLandscapeBuilder.build(Self.settings(seed: 8)), in: root)
        let cell = try #require(map.entries.first {
            $0.isHexGrid && MapDrilldown.targets(for: $0.id, on: map).count == 1
        })
        let targets = MapDrilldown.targets(for: cell.id, on: map)
        let model = MapDrilldownModel(root: root)

        await model.makeOffer(targets, entryId: cell.id, of: map)
        let choice = try #require(model.offer?.choices.first)
        #expect(!choice.exists)
        model.chooseExisting(choice)
        #expect(model.pickableMaps().contains { $0.id == own.id })
        #expect(!model.pickableMaps().contains { $0.id == map.id })
        await model.link(own.id)

        #expect(model.request?.mapId == own.id)
        #expect(model.linkedMaps(of: map).map { $0.spot } == [choice.spot])
        #expect(root.storedRecord(of: own.id)?.parentMapId == map.id)

        model.request = nil
        await model.makeOffer(targets, entryId: cell.id, of: map)
        #expect(model.offer == nil)
        #expect(model.request?.mapId == own.id)

        model.request = nil
        await model.unlink(choice.spot, from: map)
        await model.makeOffer(targets, entryId: cell.id, of: map)
        #expect(model.request == nil)
        #expect(model.offer?.choices.first?.exists == false)
    }

    @Test("A long press asks, also where one map is there, and offers to focus")
    func longPressAsks() async throws {
        let root = MapRootModel.previewFixture(models: [])
        let map = try await Self.save(MapLandscapeBuilder.build(Self.settings()), in: root)
        let own = try await Self.save(MapLandscapeBuilder.build(Self.settings(seed: 8)), in: root)
        let cell = try #require(map.entries.first {
            $0.isHexGrid && MapDrilldown.targets(for: $0.id, on: map).count == 1
        })
        let targets = MapDrilldown.targets(for: cell.id, on: map)
        let model = MapDrilldownModel(root: root)
        await model.makeOffer(targets, entryId: cell.id, of: map)
        model.chooseExisting(try #require(model.offer?.choices.first))
        await model.link(own.id)
        model.request = nil

        await model.makeOffer(targets, entryId: cell.id, of: map, focus: {})

        #expect(model.request == nil)
        #expect(model.offer?.focus != nil)
        #expect(model.offer?.choices.first?.exists == true)
    }

    @Test("A tile is drawn, linked to a map of the list and removed")
    func tiles() async throws {
        let root = MapRootModel.previewFixture(models: [])
        let map = try await Self.save(MapLandscapeBuilder.build(Self.settings()), in: root)
        let own = try await Self.save(MapLandscapeBuilder.build(Self.settings(seed: 8)), in: root)
        let model = MapDrilldownModel(root: root)
        model.showAreas(of: map)
        let revision = model.tilesRevision

        await model.addArea(CGRect(x: 0.2, y: 0.2, width: 0.3, height: 0.3), on: map)
        let area = try #require(model.areas.first)
        #expect(area.mapId == nil)
        #expect(model.tilesRevision > revision)
        model.offer = nil

        await model.pickMap(for: area, on: map)
        await model.link(own.id)
        let label = try #require(model.tileLabels(of: map, canvasSize: CGSize(width: 1000, height: 500)).first)
        #expect(label.hasMap)
        #expect(label.title == own.name)
        #expect(abs(label.point.x - 350) < 0.001 && abs(label.point.y - 175) < 0.001)
        // No entry of the map: fog and older versions know nothing of a tile.
        #expect(root.itemController.itemSync(for: map.id)?.entries.contains { $0.roomType == .tile } == false)

        await model.removeArea(area.frame, from: map)
        #expect(model.areas.isEmpty)
    }

    @Test("A frame on a world opens a closer landscape of that ground, with the climate of where it lies")
    func opensFramesOfAWorld() async throws {
        let root = MapRootModel.previewFixture(models: [])
        var settings = Self.settings(.continents, size: .large)
        settings.scale = .world
        let map = try await Self.save(MapLandscapeBuilder.build(settings), in: root)

        let north = try #require(MapDrilldownSources.area(frame: CGRect(x: 0.6, y: 0, width: 0.2, height: 0.12), on: map))
        #expect(north.settings.scale == .region)
        #expect(north.settings.climate == .arctic)
        #expect(north.settings.kind != .continents)
        let south = try #require(MapDrilldownSources.area(frame: CGRect(x: 0.6, y: 0.88, width: 0.2, height: 0.12), on: map))
        #expect(south.settings.climate == .jungle)
    }

    @Test("A picture fills a frame, and the way back is the way that was taken")
    func fillsFramesWithPictures() async throws {
        let root = MapRootModel.previewFixture(models: [])
        let first = try await Self.save(MapLandscapeBuilder.build(Self.settings()), in: root)
        let second = try await Self.save(MapLandscapeBuilder.build(Self.settings(seed: 8)), in: root)
        let model = MapDrilldownModel(root: root)
        model.showAreas(of: first)

        await model.addArea(CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.3), on: first)
        let frame = try #require(model.areas.first?.frame)
        #expect(model.areas.first?.mapId == nil)

        model.choosePicture(for: frame)
        await model.addPictureMap(try Self.picture(width: 400, height: 300), name: "Vestrach")
        let closer = try #require(model.request)
        #expect(closer.isPrivate)
        #expect(model.areas.first?.name == "Vestrach")
        let map = try #require(root.itemController.itemSync(for: closer.mapId))
        #expect(map.generation?.parentMapId == first.id)
        #expect(map.width > map.height)

        // Linked from a second map too, zooming out returns to the one the way led from.
        #expect(model.parent(of: map) == first.id)
        model.went(MapDrilldownModel.Request(mapId: map.id), from: second.id)
        #expect(model.parent(of: map) == second.id)
        model.went(MapDrilldownModel.Request(mapId: second.id, isBack: true), from: map.id)
        #expect(model.parent(of: second) == nil)

        await model.removeArea(frame, from: first)
        #expect(model.areas.isEmpty)
        #expect(root.itemController.itemSync(for: map.id) != nil)
    }

    private static func picture(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(red: 0.3, green: 0.5, blue: 0.2, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test("The numbered buildings of a village open a house with their story")
    func opensHouses() async throws {
        let root = MapRootModel.previewFixture(models: [])
        var settings = MapSettlementSettings()
        settings.size = .small
        settings.seed = 5
        let place = MapSettlementBuilder.build(settings)
        let texts = MapSettlementModel.tableTexts(for: place, typed: "", code: "en")
        let saved = await root.saveSettlementMap(place, texts: texts, languageCode: "en", pictureStore: Self.pictureStore)
        let id = try #require(saved)
        let map = try #require(root.itemController.itemSync(for: id))

        for item in place.places {
            let targets = MapDrilldown.targets(for: item.id, on: map)
            #expect(targets == (item.kind.isOpen ? [] : [.building(entryId: item.id)]))
            guard !item.kind.isOpen else { continue }
            let house = try #require(MapDrilldownSources.house(entryId: item.id, on: map))
            #expect(house.settings.structure == .building)
            #expect(house.settings.purpose.structures.contains(.building))
            #expect(!house.title.isEmpty)
            #expect(house.story == map.entries.first { $0.id == item.id }?.content)
        }
    }

    @Test("Every place of a village is built as a building of its time", arguments: MapPeriod.allCases)
    func purposesFitTheTime(period: MapPeriod) {
        for kind in MapSettlementPlaceKind.allCases {
            let purpose = MapDrilldownSources.purpose(of: kind, in: period)
            #expect(purpose.period == period)
            #expect(purpose.structures.contains(.building))
        }
    }

    // MARK: - The record

    @Test("The wizard's answers are kept by the coded map, the database and a copy, and never sent to players")
    func keepsTheRecord() async throws {
        let store = try PersistentTestStore(bundles: [CoreRPG.Resources.bundle, MapRPG.Resources.bundle])
        let sut = DataController(context: store.context, token: NetworkModules.map.token)
        var place = MapGeneratorSettings()
        place.floorStyle = .texture(.marble)
        place.idea = "A secret"
        let record = MapGeneratorRecord(
            parentMapId: UUID(), language: "de", place: place, links: ["hex:1:2": UUID()],
            world: MapWorldMembership(adventureFolderId: UUID(), mapFolderId: nil, adventureId: UUID())
        )
        let model = MapModel(id: UUID(), name: "House")
        model.generation = record

        #expect(try JSONDecoder().decode(MapModel.self, from: JSONEncoder().encode(model)).generation == record)
        #expect(model.copy().generation == record)
        #expect(MapSnapshot(model).redactedForNonMaster().generation == nil)

        try sut.replaceSync(id: model.id, with: model)
        try await sut.save()
        let fetched = try #require(try await sut.fetch(id: model.id) as? MapModel)
        #expect(fetched.generation == record)
    }

    /// A record as this version stored it. A new, not optional property of a settings type breaks this test: stored records
    /// would no longer be read.
    @Test("A stored record is still read")
    func readsStoredRecords() throws {
        let json = """
        {"landscape":{"courses":[],"roads":[],"scaling":{"coastAngle":1,"crater":[2,3],"lowest":0.1,"span":0.8,"water":0.2},\
        "settings":{"hasRivers":true,"hasRoads":true,"kind":"coast","look":"painted","name":"","relief":"normal",\
        "scale":"region","seed":7,"size":"small"},"tileX":1,"tileY":0,"villages":[],\
        "worldId":"00000000-0000-0000-0000-000000000001"},\
        "settlement":{"places":[],"settings":{"hasFields":true,"hasMarket":true,"hasParks":true,"hasSlums":true,\
        "hasWall":false,"idea":"","kind":"village","layout":"grown","look":"painted","name":"","period":0,"seed":1,\
        "showsNumbers":true,"showsOutlines":true,"size":"medium","water":"none"}}}
        """
        let record = try #require(MapGeneratorRecord(storedData: Data(json.utf8)))

        #expect(record.landscape?.settings.seed == 7)
        #expect(record.landscape?.tileX == 1)
        #expect(record.settlement?.settings.size == .medium)
    }
}
#endif

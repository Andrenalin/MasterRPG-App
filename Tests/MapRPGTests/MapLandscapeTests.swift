// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import MapRPG

@Suite("Landscape generator")
struct MapLandscapeTests {
    private static func settings(
        _ kind: MapLandscapeKind, scale: MapLandscapeScale = .region, size: MapLandscapeSize = .small, seed: UInt64 = 3
    ) -> MapLandscapeSettings {
        var settings = MapLandscapeSettings()
        settings.kind = kind
        settings.scale = scale
        settings.size = size
        settings.seed = seed
        return settings
    }

    @Test("The players get the name of a village once the hex under it is revealed")
    @MainActor
    func placeCalloutsFollowTheHexes() throws {
        func square(_ origin: Double, _ side: Double) -> [CGPoint] {
            [CGPoint(x: origin, y: origin), CGPoint(x: origin + side, y: origin),
             CGPoint(x: origin + side, y: origin + side), CGPoint(x: origin, y: origin + side)]
        }
        let village = MapEntryModel(id: UUID(), name: "1. Oakford", content: "", coordinates: square(100, 40), isShown: true)
        let hex = MapEntryModel(id: UUID(), name: "", content: "", coordinates: square(80, 80))
        let map = MapModel(id: UUID(), name: "Region", category: .landscape, entries: [village, hex], width: 600, height: 400)

        #expect(map.placeCallouts(isGameMaster: false).isEmpty)
        let master = try #require(map.placeCallouts(isGameMaster: true).first)
        #expect(master.title == "Oakford")
        #expect(master.point == CGPoint(x: 120, y: 120))
        #expect(master.isHidden)

        var entries = map.entries
        entries[1].isShown = true
        map.entries = entries

        #expect(map.placeCallouts(isGameMaster: false).map(\.title) == ["Oakford"])
    }

    @Test("The same answers give the same land, another seed gives other land")
    func isSeeded() {
        let first = MapLandscapeBuilder.build(Self.settings(.hills))
        #expect(first == MapLandscapeBuilder.build(Self.settings(.hills)))
        #expect(first.heights != MapLandscapeBuilder.build(Self.settings(.hills, seed: 4)).heights)
    }

    @Test("Every kind of land has a readable terrain at both scales", arguments: MapLandscapeKind.allCases, MapLandscapeScale.allCases)
    func buildsEveryKind(kind: MapLandscapeKind, scale: MapLandscapeScale) throws {
        let landscape = MapLandscapeBuilder.build(Self.settings(kind, scale: scale))
        let terrain = landscape.terrain

        #expect(terrain.isValid)
        #expect(landscape.heights.allSatisfy { $0 >= 0 && $0 <= 1 })
        // Something rises: a flat board would be no landscape.
        #expect((landscape.heights.max() ?? 0) > 0.3)
        #expect(terrain.scenery.count <= MapTerrain.maximumScenery)
        #expect(terrain.scenery.allSatisfy { $0.x >= 0 && $0.x <= 1 && $0.y >= 0 && $0.y <= 1 && $0.radius > 0 })

        let water = landscape.shore.count { $0 < 0 }
        if kind.waterShare == 0 {
            #expect(water == 0)
        } else {
            #expect(water > 0)
        }
        let canvas = CGRect(origin: .zero, size: landscape.raster.canvas).insetBy(dx: -1, dy: -1)
        #expect(landscape.courses.allSatisfy { $0.points.count == $0.widths.count && $0.points.allSatisfy(canvas.contains) })
        #expect(landscape.roads.allSatisfy { $0.allSatisfy(canvas.contains) })
    }

    @Test("Without rivers and roads there are none")
    func optionsAreKept() {
        var settings = Self.settings(.hills, size: .medium)
        settings.hasRivers = false
        settings.hasRoads = false
        let landscape = MapLandscapeBuilder.build(settings)

        #expect(landscape.courses.isEmpty)
        #expect(landscape.roads.isEmpty)
        #expect(!landscape.scenery.contains { $0.kind == MapTerrainScenery.Kind.house.rawValue })
    }

    @Test("Without the grid the picture has no hex lines, and the land stays the same")
    func gridCanBeLeftOut() throws {
        var settings = Self.settings(.hills)
        #expect(settings.showsGrid)
        let lined = MapLandscapeBuilder.build(settings)
        settings.showsGrid = false
        let plain = MapLandscapeBuilder.build(settings)

        #expect(plain.heights == lined.heights)
        #expect(plain.scenery == lined.scenery)
        let linedPicture = try #require(MapLandscapeRenderer.image(of: lined, scale: 0.5)?.dataProvider?.data as Data?)
        let plainPicture = try #require(MapLandscapeRenderer.image(of: plain, scale: 0.5)?.dataProvider?.data as Data?)
        #expect(linedPicture != plainPicture)
        let stored = try JSONDecoder().decode(MapLandscapeSettings.self, from: JSONEncoder().encode(settings))
        #expect(!stored.showsGrid)
    }

    @Test("The next map of a landscape starts from its answers and keeps the grid choice of its own", arguments: [true, false])
    func gridChoiceOfTheNextMap(showsGrid: Bool) {
        var stored = Self.settings(.coast)
        stored.showsGrid = !showsGrid
        let source = MapBesideSource(inheritance: .none, settings: stored, keepsAnswers: true)
        var asked = stored
        asked.kind = .desert
        asked.showsGrid = showsGrid

        source.decide(&asked)

        #expect(asked.kind == .coast)
        #expect(asked.showsGrid == showsGrid)
    }

    @Test("The hex cells cover the whole map", arguments: MapLandscapeSize.allCases)
    func hexesCoverTheMap(size: MapLandscapeSize) {
        var settings = MapLandscapeSettings()
        settings.size = size
        let canvas = settings.canvasSize
        let cells = MapHexGridGeometry.grid(for: MapLandscapeSettings.hexRadius, in: CGRect(origin: .zero, size: canvas))
            .filter { MapHexGridGeometry.hasArea($0.coordinates) }
        let covered = cells.reduce(0.0) { total, cell in
            var doubled = 0.0
            for index in cell.coordinates.indices {
                let next = cell.coordinates[(index + 1) % cell.coordinates.count]
                doubled += cell.coordinates[index].x * next.y - next.x * cell.coordinates[index].y
            }
            return total + abs(doubled) / 2
        }

        #expect(abs(covered - canvas.width * canvas.height) < canvas.width * canvas.height * 0.005)
        #expect(cells.allSatisfy { $0.isHexGrid && !$0.isShown })
    }

    // MARK: - Terrain

    /// A slope that rises from the west to the east.
    private let slope = MapTerrain(columns: 3, rows: 2, heights: Data([0, 100, 200, 0, 100, 200]), relief: 0.1)

    @Test("Heights are read between the samples")
    func readsBetweenSamples() {
        #expect(abs(slope.level(x: 0.25, y: 0.5) - 50.0 / 255) < 0.000_1)
        #expect(slope.level(x: -1, y: 0) == 0)
        #expect(abs(slope.level(x: 2, y: 9) - 200.0 / 255) < 0.000_1)
        let canvas = CGSize(width: 400, height: 200)
        #expect(abs(slope.height(at: CGPoint(x: 400, y: 0), canvas: canvas) - 200.0 / 255 * 40) < 0.000_1)
    }

    @Test("A grid that does not fit its size is not read")
    func rejectsBrokenData() throws {
        var broken = slope
        broken.rows = 40
        #expect(!broken.isValid)
        #expect(broken.level(x: 0.5, y: 0.5) == 0)
        #expect(MapTerrain(storedData: broken.storedData) == nil)
        #expect(MapTerrain(storedData: Data("nonsense".utf8)) == nil)
        #expect(MapTerrain(storedData: slope.storedData) == slope)
    }

    @Test("A decoded package keeps only as many solids as the database reads")
    func trimsSolidsOnDecode() throws {
        var terrain = slope
        terrain.scenery = Array(repeating: MapTerrainScenery(kind: .rock, x: 0.5, y: 0.5, radius: 0.01), count: MapTerrain.maximumScenery + 1)
        let block = MapTerrainBuilding(x: 0.5, y: 0.5, width: 0.01, depth: 0.01, angle: 0, height: 0.01, roof: 0, wallColor: 0, roofColor: 0)
        terrain.buildings = Array(repeating: block, count: MapTerrain.maximumBuildings + 1)

        let decoded = try JSONDecoder().decode(MapTerrain.self, from: JSONEncoder().encode(terrain))

        #expect(decoded.scenery.count == MapTerrain.maximumScenery)
        #expect(decoded.buildings?.count == MapTerrain.maximumBuildings)
    }

    @Test("A quarter turn of the canvas turns the ground and what stands on it")
    func turnsWithTheCanvas() {
        var terrain = slope
        terrain.scenery = [MapTerrainScenery(kind: .rock, x: 1, y: 0, radius: 0.01)]
        let old = CGSize(width: 400, height: 200)
        let turned = terrain.transformed(from: old, to: CGSize(width: 200, height: 400)) {
            CGPoint(x: old.height - $0.y, y: $0.x)
        }

        #expect(turned.columns == 2)
        #expect(turned.rows == 3)
        // The east, which was high, is now the south.
        #expect(abs(turned.level(x: 0.5, y: 1) - 200.0 / 255) < 0.01)
        #expect(abs(turned.level(x: 0.5, y: 0)) < 0.01)
        #expect(abs(turned.scenery[0].x - 1) < 0.000_1)
        #expect(abs(turned.scenery[0].y - 1) < 0.000_1)
    }

    // MARK: - The map

    @MainActor
    @Test("The relief is kept by the coded map, the database and a copy")
    func keepsTheTerrain() async throws {
        let store = try PersistentTestStore(bundles: [CoreRPG.Resources.bundle, MapRPG.Resources.bundle])
        let sut = DataController(context: store.context, token: NetworkModules.map.token)
        var terrain = slope
        terrain.sceneryWash = 0.5
        terrain.scenery = [MapTerrainScenery(kind: .conifer, x: 0.25, y: 0.75, radius: 0.01)]
        let model = MapModel(id: UUID(), name: "Land", category: .landscape, terrain: terrain)

        let decoded = try JSONDecoder().decode(MapModel.self, from: JSONEncoder().encode(model))
        #expect(decoded.terrain == terrain)
        #expect(model.copy().terrain == terrain)
        #expect(model.duplicate().terrain == terrain)

        try sut.replaceSync(id: model.id, with: model)
        try await sut.save()
        let fetched = try #require(try await sut.fetch(id: model.id) as? MapModel)
        #expect(fetched.terrain == terrain)
        #expect(fetched.category == .landscape)
    }

    @MainActor
    @Test("Saving a landscape makes a hex map with hidden cells and the relief")
    func savesAMap() async throws {
        let root = try await MockRoot.importTestData()
        let landscape = MapLandscapeBuilder.build(Self.settings(.coast, scale: .battlefield))
        let photoId = UUID()

        let saved = await root.saveLandscapeMap(
            landscape, name: "Shore", description: "A shore",
            pictureStore: MapRootModel.GeneratedPictureStore(add: { _, _ in photoId }, remove: { _ in })
        )

        let mapId = try #require(saved)
        let model = try #require(root.itemController.itemSync(for: mapId))
        #expect(model.name == "Shore")
        #expect(model.category == .landscape)
        #expect(model.terrain == landscape.terrain)
        #expect(model.width == landscape.raster.canvas.width)
        #expect(!model.entries.isEmpty)
        #expect(model.entries.allSatisfy { $0.isHexGrid && !$0.isShown })
        #expect(model.pixelsPerMeter > 0)
        #expect(model.hexMapScale == MapLandscapeSettings.hexRadius)
        #expect(model.isFlashlightOn)
        #expect(model.hasShadedHexCells)
        try await MockRoot.resetTestData(for: root)
    }

    /// The picture is in the store at once: a map that waits for the next autosave is lost by a crash, and leaves it alone.
    @MainActor
    @Test("A saved landscape is written at once, not with the next autosave")
    func writesTheMapAtOnce() async throws {
        let store = try PersistentTestStore(bundles: [CoreRPG.Resources.bundle, MapRPG.Resources.bundle])
        let root = MapRootModel.previewFixture(models: [])
        let dataController = DataController(context: store.context, token: NetworkModules.map.token)
        root.itemController.itemDataModel.dataController = dataController
        let photoId = UUID()

        let saved = await root.saveLandscapeMap(
            MapLandscapeBuilder.build(Self.settings(.coast, scale: .battlefield)), name: "Shore", description: "",
            pictureStore: MapRootModel.GeneratedPictureStore(add: { _, _ in photoId }, remove: { _ in })
        )

        let mapId = try #require(saved)
        #expect(await !dataController.hasPendingOperation(for: mapId))
        #expect(try await dataController.fetch(id: mapId) != nil)
    }

    @Test("A region has a town and villages, a battlefield has none")
    func settlements() {
        let region = MapLandscapeBuilder.build(Self.settings(.hills, size: .medium))
        let settled = region.settlements.filter { $0.landmark == nil }
        #expect(settled.count >= 2)
        #expect(settled.map(\.isTown) == [true] + Array(repeating: false, count: settled.count - 1))
        #expect(MapLandscapeBuilder.build(Self.settings(.hills, scale: .battlefield)).settlements.isEmpty)
        var noRoads = Self.settings(.hills, size: .medium)
        noRoads.hasRoads = false
        #expect(MapLandscapeBuilder.build(noRoads).settlements.isEmpty)
    }

    @Test("A region has landmarks of several kinds, apart from the villages and with no village map behind them")
    @MainActor
    func landmarks() async throws {
        let root = MapRootModel.previewFixture(models: [])
        let landscape = MapLandscapeBuilder.build(Self.settings(.hills, size: .medium))
        let landmarks = landscape.settlements.filter { $0.landmark != nil }
        #expect(landmarks.count >= 3)
        #expect(Set(landmarks.compactMap(\.landmark)).count >= 3)
        // The villages come first: their numbers are the ones a story and a neighbouring map count on.
        #expect(landscape.settlements.drop { $0.landmark == nil }.allSatisfy { $0.landmark != nil })
        for (index, first) in landmarks.enumerated() {
            for other in landscape.settlements.filter({ $0 != first }) {
                #expect(hypot(first.center.x - other.center.x, first.center.y - other.center.y) > MapLandscapeSettings.hexWidth * 2, "\(index)")
            }
        }
        let drawn = Set(landscape.scenery.compactMap { MapTerrainScenery.Kind(rawValue: $0.kind) }.filter(\.isPlace))
        #expect(drawn.isSuperset(of: Set(landmarks.compactMap { $0.landmark?.sceneryKind }) .union([.city, .village])))

        let texts = MapLandscapeModel.tableTexts(for: landscape, typed: "", code: "en")
        let photoId = UUID()
        let saved = await root.saveLandscapeMap(
            landscape, name: texts.title, description: texts.summary, places: texts.places, languageCode: "en",
            pictureStore: MapRootModel.GeneratedPictureStore(add: { _, _ in photoId }, remove: { _ in })
        )
        let mapId = try #require(saved)
        let map = try #require(root.itemController.itemSync(for: mapId))
        let records = try #require(map.generation?.landscape?.villages)
        let landmark = try #require(records.first { $0.landmark != nil })
        let village = try #require(records.first { $0.landmark == nil })
        #expect(MapDrilldown.targets(for: landmark.entryId, on: map).isEmpty)
        #expect(MapDrilldown.targets(for: village.entryId, on: map) == [.village(entryId: village.entryId)])
        // Its name stands above its drawing.
        let callouts = map.placeCallouts(isGameMaster: true)
        #expect(callouts.count == landscape.settlements.count)
        #expect(callouts.allSatisfy { $0.lift > 0 })
    }

    @Test("A land without settlements and roads has no landmarks, nor has a battlefield")
    func noLandmarks() {
        var settings = Self.settings(.hills, size: .medium)
        settings.hasRoads = false
        #expect(MapLandscapeBuilder.build(settings).settlements.isEmpty)
        #expect(MapLandscapeBuilder.build(Self.settings(.hills, scale: .battlefield)).settlements.isEmpty)
    }

    @Test("Every place has a drawing in every look", arguments: MapLandscapeLook.allCases)
    func drawsEveryPlace(look: MapLandscapeLook) throws {
        var settings = Self.settings(.hills)
        settings.look = look
        settings.showsGrid = false
        var landscape = MapLandscapeBuilder.build(settings)
        landscape.scenery = []
        let empty = try #require(MapLandscapeRenderer.image(of: landscape, scale: 0.25)?.dataProvider?.data as Data?)
        for kind in MapTerrainScenery.Kind.allCases where kind.isPlace {
            landscape.scenery = [MapTerrainScenery(kind: kind, x: 0.5, y: 0.5, radius: 0.08)]
            let picture = try #require(MapLandscapeRenderer.image(of: landscape, scale: 0.25)?.dataProvider?.data as Data?)
            #expect(picture != empty, "\(kind)")
        }
    }

    @Test("Saving a region gives every village and town a shown room with its name, below the hidden cells")
    @MainActor
    func savesPlaces() async throws {
        let root = MapRootModel.previewFixture(models: [])
        let landscape = MapLandscapeBuilder.build(Self.settings(.hills, size: .medium))
        let texts = MapLandscapeModel.tableTexts(for: landscape, typed: "", code: "en")
        #expect(texts.places.count == landscape.settlements.count)
        #expect(Set(texts.places.values.map(\.name)).count == texts.places.count)
        let photoId = UUID()

        let saved = await root.saveLandscapeMap(
            landscape, name: texts.title, description: texts.summary, places: texts.places, languageCode: "en",
            pictureStore: MapRootModel.GeneratedPictureStore(add: { _, _ in photoId }, remove: { _ in })
        )

        let mapId = try #require(saved)
        let model = try #require(root.itemController.itemSync(for: mapId))
        let rooms = model.entries.filter(\.isRoom)
        #expect(rooms.count == landscape.settlements.count)
        #expect(rooms.allSatisfy { $0.isShown })
        #expect(rooms.first?.content.hasPrefix("Town") == true)
        #expect(model.entries.prefix(rooms.count).allSatisfy { $0.isRoom })
        #expect(model.entries.dropFirst(rooms.count).allSatisfy { $0.isHexGrid && !$0.isShown })
    }

    // MARK: - Pictures

    /// Draws samples into the folder named by `TEST_RUNNER_MAP_LANDSCAPE_PICTURES`, to look at them. Off by default.
    @Test("Pictures of samples", .enabled(if: ProcessInfo.processInfo.environment["MAP_LANDSCAPE_PICTURES"] != nil))
    func drawsSamples() throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["MAP_LANDSCAPE_PICTURES"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var samples: [(String, MapLandscapeSettings)] = []
        for (name, kind, scale) in [("world", MapLandscapeKind.continents, MapLandscapeScale.world), ("desert", .desert, .region)] {
            var settings = Self.settings(kind, scale: scale, size: .huge, seed: 7)
            samples.append(("\(name)-huge", settings))
            settings.look = .parchment
            samples.append(("\(name)-parchment", settings))
        }
        for (index, kind) in MapLandscapeKind.allCases.enumerated() {
            var settings = Self.settings(kind, size: .medium, seed: 11 + UInt64(index))
            samples.append(("\(kind.rawValue)-painted", settings))
            settings.scale = .battlefield
            settings.size = .small
            samples.append(("\(kind.rawValue)-battlefield", settings))
        }
        for look in [MapLandscapeLook.parchment, .topographic] {
            var settings = Self.settings(.mountains, size: .medium, seed: 12)
            settings.look = look
            samples.append(("mountains-\(look.rawValue)", settings))
        }
        for (name, settings) in samples {
            let start = Date()
            let landscape = MapLandscapeBuilder.build(settings)
            let image = try #require(MapLandscapeRenderer.image(of: landscape, scale: 0.6))
            print("LANDSCAPE \(name): \(Date().timeIntervalSince(start)) s, \(landscape.scenery.count) solids, terrain \(landscape.terrain.storedData?.count ?? 0) bytes")
            let url = folder.appendingPathComponent("\(name).png")
            let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            #expect(CGImageDestinationFinalize(destination))
        }
    }
}
#endif

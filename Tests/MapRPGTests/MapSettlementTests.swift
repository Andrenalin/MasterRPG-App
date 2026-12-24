// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import CoreRPG
import Foundation
import GeneratorRPG
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import MapRPG

@Suite("Village and city generator")
struct MapSettlementTests {
    private static func settings(
        _ kind: MapSettlementKind, size: MapLandscapeSize = .medium, period: MapPeriod = .fantasy,
        layout: MapSettlementLayout = .grown, water: MapSettlementWater = .none, wall: Bool = false, seed: UInt64 = 5
    ) -> MapSettlementSettings {
        var settings = MapSettlementSettings()
        settings.kind = kind
        settings.size = size
        settings.period = period
        settings.layout = layout
        settings.water = water
        settings.hasWall = wall
        settings.seed = seed
        return settings
    }

    nonisolated private static var samples: [MapSettlementSettings] {
        var result: [MapSettlementSettings] = []
        var seed: UInt64 = 40
        for kind in MapSettlementKind.allCases {
            for layout in MapSettlementLayout.allCases {
                for water in MapSettlementWater.allCases {
                    seed += 1
                    let period = MapPeriod.allCases[Int(seed) % MapPeriod.allCases.count]
                    result.append(settings(
                        kind, size: seed.isMultiple(of: 2) ? .small : .medium, period: period, layout: layout, water: water,
                        wall: seed.isMultiple(of: 3), seed: seed
                    ))
                }
            }
        }
        return result
    }

    @Test("The same answers give the same place, another seed another one")
    func isSeeded() {
        let first = MapSettlementBuilder.build(Self.settings(.village))
        #expect(first == MapSettlementBuilder.build(Self.settings(.village)))
        #expect(first.buildings != MapSettlementBuilder.build(Self.settings(.village, seed: 6)).buildings)
    }

    @Test("A place has most of its buildings and its important places, numbered without gaps", arguments: samples)
    func buildsPlaces(settings: MapSettlementSettings) {
        let place = MapSettlementBuilder.build(settings)
        #expect(place.buildings.count >= settings.buildingCount * 7 / 10, "\(place.buildings.count) of \(settings.buildingCount)")
        let wanted = MapSettlementPlaceKind.count(kind: settings.kind, size: settings.size) + 1
        #expect(place.places.count >= wanted - 2, "\(place.places.count) of \(wanted) places")
        #expect(place.places.map(\.number) == Array(1...place.places.count))
        #expect(place.places.first?.kind == .marketSquare)
        #expect(place.buildings.compactMap(\.placeNumber).count == place.places.count - 1)
        #expect(!place.streets.isEmpty)
        #expect(place.walls.isEmpty != settings.hasWall)
    }

    @Test("No buildings share ground, and none stands in the water or on the square", arguments: samples)
    func buildingsStandFree(settings: MapSettlementSettings) {
        let place = MapSettlementBuilder.build(settings)
        let boxes = place.buildings.map(\.box)
        var overlapping = 0
        for (index, box) in boxes.enumerated() {
            for other in boxes.dropFirst(index + 1) where box.overlaps(other) { overlapping += 1 }
        }
        #expect(overlapping == 0)
        #expect(!boxes.contains { MapSettlementGeometry.contains(place.sea, $0.center) })
        #expect(!boxes.contains { MapSettlementGeometry.contains(place.square, $0.center) })
        let canvas = CGRect(origin: .zero, size: place.canvas)
        #expect(boxes.allSatisfy { $0.corners.allSatisfy(canvas.contains) })
        // The market square is dry, and no road runs out into the sea.
        let river = Array(zip(place.river, place.river.dropFirst()))
        #expect(!place.square.contains { corner in
            river.contains { MapSettlementGeometry.distance(from: corner, toSegment: $0, $1) < place.riverWidth / 2 }
        })
        #expect(!place.streets.contains { street in street.points.contains { MapSettlementGeometry.contains(place.sea, $0) } })
    }

    @Test("The buildings stand on level ground and are stored with the terrain")
    func terrain() throws {
        let place = MapSettlementBuilder.build(Self.settings(.city, size: .small, wall: true))
        let terrain = place.terrain
        #expect(terrain.isValid)
        #expect((terrain.buildings?.count ?? 0) == place.parts.count)
        let read = try #require(MapTerrain(storedData: terrain.storedData))
        #expect(read == terrain)
        // A pin in a building stands on its roof, one on the street on the ground.
        let house = try #require(place.buildings.first?.parts.first)
        #expect(terrain.buildingTop(at: house.box.center, canvas: place.canvas) > 0)
        #expect(terrain.buildingTop(at: .zero, canvas: place.canvas) == 0)
    }

    @Test("Houses come in many shapes and heights, under textured roofs", arguments: MapPeriod.allCases)
    func variety(period: MapPeriod) throws {
        let place = MapSettlementBuilder.build(Self.settings(.city, period: period, seed: 7))
        let houses = place.buildings.filter { $0.placeNumber == nil }
        // Houses of one and of several blocks, of many heights, round and square ones.
        #expect(Set(houses.map(\.parts.count)).count >= 2)
        #expect(Set(houses.map { $0.parts.map(\.reach).max() ?? 0 }).count >= 4)
        #expect(Set(place.parts.map(\.floors)).count >= 4)
        #expect(Set(place.parts.map(\.roof)).count >= 3)
        #expect(Set(place.parts.compactMap(\.top.texture)).count >= 3)
        #expect(place.parts.contains { $0.isRound })
        // Every block stands on its lot, give or take an awning or a sail.
        #expect(place.buildings.allSatisfy { building in
            let lot = building.box.grown(by: 2 * place.settings.pixelsPerMeter)
            return building.parts.allSatisfy { MapSettlementGeometry.contains(lot.corners, $0.box.center) }
        })
        #expect(!place.terrain.textureIds.isEmpty)
    }

    @Test("Old places get towers, temples and great houses, and a well on the square")
    func landmarks() {
        let city = MapSettlementBuilder.build(Self.settings(.city, size: .huge, seed: 11))
        let kinds = Set(city.places.map(\.kind))
        for kind in [MapSettlementPlaceKind.temple, .fortress, .manor, .villa, .wizardTower, .watchtower, .chapel] {
            #expect(kinds.contains(kind), "\(kind)")
        }
        #expect(!city.props.isEmpty)
        // A tower stands high over the houses around it.
        let tower = city.places.first { $0.kind == .wizardTower }.flatMap { place in
            city.buildings.first { $0.placeNumber == place.number }
        }
        #expect((tower?.parts.map(\.reach).max() ?? 0) > 20)
    }

    @Test("A large village can have a fortress, a manor and a watchtower, a huge one a villa too")
    func villageLandmarks() {
        let large = MapSettlementBuilder.build(Self.settings(.village, size: .large, seed: 11))
        let huge = MapSettlementBuilder.build(Self.settings(.village, size: .huge, water: .river, seed: 11))
        #expect(Set(large.places.map(\.kind)).isSuperset(of: [.fortress, .manor, .watchtower]))
        #expect(Set(huge.places.map(\.kind)).isSuperset(of: [.fortress, .manor, .watchtower, .villa]))
    }

    @Test(
        "Every kind of important place has a building on its lot",
        arguments: MapSettlementPlaceKind.allCases.filter { $0 != .marketSquare }, MapPeriod.allCases
    )
    func everyKindBuilds(kind: MapSettlementPlaceKind, period: MapPeriod) {
        let size = kind.lot
        var lot = MapSettlementLot(
            lot: MapSettlementBox(center: CGPoint(x: 500, y: 500), width: size.width * 10, depth: size.depth * 10, angle: 0.4), meter: 10
        )
        var random = MapGeneratorRandom(seed: 3)
        kind.build(on: &lot, period: period, random: &random)
        #expect(!lot.parts.isEmpty)
        #expect(lot.parts.allSatisfy { $0.height > 0 && $0.box.width > 0 && $0.box.depth > 0 })
    }

    @Test("Every shape of house fits its lot", arguments: MapSettlementHouse.allCases)
    func everyHouseBuilds(house: MapSettlementHouse) {
        for seed in UInt64(1)...8 {
            let box = MapSettlementBox(
                center: CGPoint(x: 500, y: 500), width: 100 * house.lotFactor.width, depth: 80 * house.lotFactor.depth, angle: 1.1
            )
            var lot = MapSettlementLot(lot: box, meter: 10)
            var random = MapGeneratorRandom(seed: seed)
            house.build(on: &lot, random: &random)
            #expect(!lot.parts.isEmpty)
            #expect(lot.parts.allSatisfy { MapSettlementGeometry.contains(box.grown(by: 15).corners, $0.box.center) })
        }
    }

    @Test("Terrain saved without buildings still reads")
    func oldTerrain() throws {
        let data = Data(#"{"columns":2,"rows":2,"heights":"AAAAAA==","relief":0.1,"scenery":[],"sceneryWash":0}"#.utf8)
        let terrain = try #require(MapTerrain(storedData: data))
        #expect(terrain.buildings == nil)
    }

    @Test("A resized picture keeps every building where it was")
    func resized() throws {
        let place = MapSettlementBuilder.build(Self.settings(.village))
        let terrain = place.terrain
        let half = CGSize(width: place.canvas.width / 2, height: place.canvas.height / 2)
        let moved = terrain.transformed(from: place.canvas, to: half) { CGPoint(x: $0.x / 2, y: $0.y / 2) }
        let before = try #require(terrain.buildings?.first)
        let after = try #require(moved.buildings?.first)
        #expect(abs(before.x - after.x) < 0.001 && abs(before.width - after.width) < 0.001 && abs(before.angle - after.angle) < 0.001)
    }

    // MARK: - Words

    @Test("Without a model every place has a name of its own, a host and a text", arguments: MapPeriod.allCases)
    @MainActor
    func tableWords(period: MapPeriod) {
        let place = MapSettlementBuilder.build(Self.settings(.city, period: period))
        let texts = MapSettlementModel.tableTexts(for: place, typed: "", code: "en")
        #expect(!texts.title.isEmpty)
        #expect(texts.places.count == place.places.count)
        for item in place.places where item.kind != .marketSquare {
            let words = texts.places[item.number]
            #expect(words?.name.isEmpty == false && words?.host.isEmpty == false && words?.text.isEmpty == false, "\(item.kind)")
        }
        let hosts = texts.places.values.map(\.host).filter { !$0.isEmpty }
        #expect(Set(hosts).count == hosts.count)
    }

    @Test("A typed name wins over the tables and the model")
    @MainActor
    func typedName() {
        let place = MapSettlementBuilder.build(Self.settings(.village))
        let texts = MapSettlementModel.tableTexts(for: place, typed: "Home", code: nil)
        #expect(texts.title == "Home")
        #expect(texts.applying(MapPlaceWriterResult(title: "Elsewhere"), typed: "Home").title == "Home")
    }

    @Test("Nobody runs the market square, even when the model names someone")
    @MainActor
    func squareHost() throws {
        let place = MapSettlementBuilder.build(Self.settings(.village))
        let square = try #require(place.places.first { $0.kind == .marketSquare })
        let texts = MapSettlementModel.tableTexts(for: place, typed: "", code: "en").applying(
            MapPlaceWriterResult(spots: [square.number: MapPlaceWriterResult.Spot(name: "Gallows Square", host: "Theron", people: "trader", text: "Stalls.")]),
            typed: ""
        )
        let words = try #require(texts.withoutSquareHost(of: place).places[square.number])
        #expect(words.name == "Gallows Square")
        #expect(words.host.isEmpty && words.people.isEmpty)
    }

    // MARK: - Saving

    @Test("The saved map has a shown room for every place, the buildings, and no hex grid")
    @MainActor
    func saves() async throws {
        let place = MapSettlementBuilder.build(Self.settings(.village, size: .small))
        let texts = MapSettlementModel.tableTexts(for: place, typed: "Oakford", code: "en")
        let root = MapRootModel.previewFixture(models: [])
        let photoId = UUID()

        let saved = await root.saveSettlementMap(
            place, texts: texts, languageCode: "en",
            pictureStore: MapRootModel.GeneratedPictureStore(add: { _, _ in photoId }, remove: { _ in })
        )

        let mapId = try #require(saved)
        let model = try #require(root.itemController.itemSync(for: mapId) as? MapModel)
        #expect(model.name == "Oakford")
        #expect(model.category == .map)
        #expect(model.entries.count == place.places.count)
        #expect(model.entries.allSatisfy { $0.roomType == .room && $0.isShown && !$0.isHexGrid })
        #expect(model.entries.contains { $0.content.contains("Tavern") && $0.content.contains("Run by: ") })
        #expect(model.terrain?.buildings?.isEmpty == false)
        #expect(model.pixelsPerMeter == place.settings.pixelsPerMeter)
    }

    // MARK: - Pictures

    /// Draws samples into the folder named by `TEST_RUNNER_SETTLEMENT_PICTURES`, to look at them. Off by default.
    @Test("Pictures of samples", .enabled(if: ProcessInfo.processInfo.environment["SETTLEMENT_PICTURES"] != nil))
    @MainActor
    func drawsSamples() throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["SETTLEMENT_PICTURES"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var looks = Self.settings(.city, period: .modern, layout: .grid, water: .coast, seed: 12)
        looks.look = .plan
        var parchment = Self.settings(.city, period: .fantasy, layout: .rings, water: .river, wall: true, seed: 9)
        parchment.look = .parchment
        let samples: [(String, MapSettlementSettings)] = [
            ("village", Self.settings(.village, water: .river, seed: 3)),
            ("city-rings", parchment),
            ("city-grid", looks),
            ("future-village", Self.settings(.village, size: .large, period: .future, layout: .grid, seed: 21))
        ]
        func write(_ image: CGImage, _ name: String) throws {
            let url = folder.appending(path: "\(name).png")
            let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            #expect(CGImageDestinationFinalize(destination))
        }
        for (name, settings) in samples {
            let place = MapSettlementBuilder.build(settings)
            let tiles = MapSettlementRenderer.tiles(for: place)
            try write(try #require(MapSettlementRenderer.image(of: place, scale: name == "village" ? 1 : 0.5, tiles: tiles)), name)
        }
        var land = MapLandscapeSettings()
        land.seed = 8
        let landscape = MapLandscapeBuilder.build(land)
        let names = landscape.settlements.indices.map { $0 == 0 ? "Stonebridge" : "Oakford \($0)" }
        try write(try #require(MapLandscapeRenderer.image(of: landscape, scale: 0.6, names: names)), "landscape-names")
    }
}
#endif

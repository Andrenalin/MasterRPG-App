// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import Testing
@testable import MapRPG

#if !os(tvOS)

/// A small drawn map: beige land, the sea along the left, a shaded range on the right, a wood and a house.
private struct DrawnMap {
    static let width = 400
    static let height = 300
    private(set) var bytes: [UInt8]

    init() {
        bytes = [UInt8](repeating: 0, count: Self.width * Self.height * 4)
        fill(x: 0..<Self.width, y: 0..<Self.height, color: (205, 195, 160))
    }

    mutating func fill(x: Range<Int>, y: Range<Int>, color: (UInt8, UInt8, UInt8)) {
        for row in y {
            for column in x {
                let index = (row * Self.width + column) * 4
                (bytes[index], bytes[index + 1], bytes[index + 2]) = color
            }
        }
    }

    mutating func circle(x: Int, y: Int, radius: Int, color: (UInt8, UInt8, UInt8)) {
        for dy in -radius...radius {
            for dx in -radius...radius where dx * dx + dy * dy <= radius * radius {
                fill(x: (x + dx)..<(x + dx + 1), y: (y + dy)..<(y + dy + 1), color: color)
            }
        }
    }

    mutating func addSea() {
        fill(x: 0..<100, y: 0..<Self.height, color: (60, 95, 140))
    }

    /// Lit and shaded flanks side by side, as mountains are drawn.
    mutating func addMountains() {
        for column in stride(from: 270, to: 370, by: 8) {
            fill(x: column..<(column + 4), y: 80..<220, color: (225, 225, 215))
            fill(x: (column + 4)..<(column + 8), y: 80..<220, color: (120, 125, 110))
        }
    }

    mutating func addTree(x: Int, y: Int) {
        circle(x: x, y: y, radius: 6, color: (50, 95, 35))
    }

    mutating func addHouse(x: Int, y: Int) {
        fill(x: (x - 8)..<(x + 8), y: (y - 6)..<(y + 6), color: (60, 45, 30))
        fill(x: (x - 6)..<(x + 6), y: (y - 4)..<(y + 4), color: (160, 100, 50))
    }

    var pixels: MapPicturePixels {
        MapPicturePixels(width: Self.width, height: Self.height, bytes: bytes)
    }

    var image: CGImage? {
        CGDataProvider(data: Data(bytes) as CFData).flatMap { provider in
            CGImage(
                width: Self.width, height: Self.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: Self.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
            )
        }
    }
}

@Suite("Picture terrain")
struct MapPictureTerrainTests {
    private func level(_ terrain: MapTerrain, _ x: Int, _ y: Int) -> Double {
        terrain.level(x: Double(x) / Double(DrawnMap.width), y: Double(y) / Double(DrawnMap.height))
    }

    @Test func mountainsRiseAboveThePlainAndTheSeaIsFlat() {
        var map = DrawnMap()
        map.addSea()
        map.addMountains()

        let terrain = MapPictureTerrainAnalyzer.terrain(of: map.pixels)

        #expect(terrain.isValid)
        #expect(terrain.isFromPicture == true)
        #expect(level(terrain, 50, 150) == 0)
        let plain = level(terrain, 180, 150)
        #expect(plain > 0 && plain < 0.2)
        #expect(level(terrain, 320, 150) > 0.5)
    }

    @Test func emptyLandStaysLevelAndBare() {
        let terrain = MapPictureTerrainAnalyzer.terrain(of: DrawnMap().pixels)

        #expect(terrain.scenery.isEmpty)
        #expect((terrain.buildings ?? []).isEmpty)
        #expect(terrain.heights.allSatisfy { $0 < 30 })
    }

    @Test func drawnTreesStandWhereTheyAreDrawn() throws {
        var map = DrawnMap()
        let crowns = [(60, 60), (120, 60), (180, 60), (60, 140), (120, 140), (180, 140)]
        for (x, y) in crowns { map.addTree(x: x, y: y) }

        let terrain = MapPictureTerrainAnalyzer.terrain(of: map.pixels)

        #expect(terrain.scenery.count >= crowns.count)
        for (x, y) in crowns {
            #expect(terrain.scenery.contains {
                hypot($0.x * Double(DrawnMap.width) - Double(x), $0.y * Double(DrawnMap.height) - Double(y)) < 7
            })
        }
    }

    @Test func aDrawnHouseBecomesABuilding() throws {
        var map = DrawnMap()
        map.addHouse(x: 200, y: 150)

        let terrain = MapPictureTerrainAnalyzer.terrain(of: map.pixels)

        let house = try #require(terrain.buildings?.first)
        #expect(abs(house.x * Double(DrawnMap.width) - 200) < 4)
        #expect(abs(house.y * Double(DrawnMap.height) - 150) < 4)
        #expect(house.height > 0)
    }

    @Test func aWoodStaysWithinTheMostSceneryAMapKeeps() {
        var map = DrawnMap()
        map.fill(x: 0..<DrawnMap.width, y: 0..<DrawnMap.height, color: (50, 95, 35))

        let terrain = MapPictureTerrainAnalyzer.terrain(of: map.pixels)

        #expect(!terrain.scenery.isEmpty)
        #expect(terrain.scenery.count <= MapTerrain.maximumScenery)
    }

    @Test func aTurnedMapIsReadOnItsOwnCanvas() async throws {
        var map = DrawnMap()
        map.addSea()
        let image = try #require(map.image)

        let terrain = try #require(await MapPictureTerrainAnalyzer.terrain(of: image, degrees: 90))

        // A quarter turn clockwise takes the sea from the left to the top.
        #expect(terrain.rows > terrain.columns)
        #expect(terrain.level(x: 0.5, y: 0.1) == 0)
        #expect(terrain.level(x: 0.5, y: 0.9) > 0)
    }

    @MainActor @Test func theActionIsOfferedForPicturesWithoutAGeneratedTerrain() {
        let map = MapModel(id: UUID(), name: "Land")
        #expect(MapPictureTerrainModel.offer(for: map) == nil)

        map.photoId = UUID()
        #expect(MapPictureTerrainModel.offer(for: map) == .create)

        var terrain = MapPictureTerrainAnalyzer.terrain(of: DrawnMap().pixels)
        map.terrain = terrain
        #expect(MapPictureTerrainModel.offer(for: map) == .remove)

        map.terrain = .removedFromPicture
        #expect(MapPictureTerrainModel.offer(for: map) == .create)

        terrain.isFromPicture = nil
        map.terrain = terrain
        #expect(MapPictureTerrainModel.offer(for: map) == nil)
    }

    @MainActor @Test func removingALandscapeShowsItsCardUntilDismissed() throws {
        let map = MapModel(id: MapModel.previewId, name: "Land", width: 400, height: 300)
        map.photoId = UUID()
        map.terrain = MapPictureTerrainAnalyzer.terrain(of: DrawnMap().pixels)
        let root = MapRootModel.previewFixture(models: [map])
        let model = root.pictureTerrainModel
        #expect(model.card(for: map) == nil)

        model.remove(for: map.id, root: root)

        let removed = try #require(root.itemController.itemSync(for: map.id))
        #expect(model.card(for: removed) == .removed)
        // Undone since: the card does not say what no longer holds.
        removed.terrain = MapPictureTerrainAnalyzer.terrain(of: DrawnMap().pixels)
        #expect(model.card(for: removed) == nil)

        removed.terrain = .removedFromPicture
        model.dismissCard(for: map.id)
        #expect(model.card(for: removed) == nil)
    }

    @Test func theOriginOfATerrainIsStored() throws {
        let terrain = MapPictureTerrainAnalyzer.terrain(of: DrawnMap().pixels)

        #expect(MapTerrain(storedData: terrain.storedData) == terrain)
    }
}

#endif

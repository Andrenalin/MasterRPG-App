// @copyright André Trettin

import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import MapRPG

@Suite("System textures")
struct MapSystemTextureTests {
    @Test("Every texture is in exactly one category of the picker")
    func categoriesCoverEveryTexture() {
        let listed = MapGeneratorFloorTexture.Category.allCases.flatMap(\.textures)
        #expect(listed.count == MapGeneratorFloorTexture.allCases.count)
        #expect(Set(listed) == Set(MapGeneratorFloorTexture.allCases))
    }

    @Test("The picker offers the new grounds, woods and metals")
    func newTexturesExist() {
        #expect(MapGeneratorFloorTexture.Category.wood.textures.contains(.lightWood))
        #expect(MapGeneratorFloorTexture.Category.wood.textures.contains(.darkWood))
        #expect(MapGeneratorFloorTexture.Category.ground.textures.contains(.blueGravel))
        #expect(MapGeneratorFloorTexture.Category.ground.textures.contains(.sand))
        #expect(MapGeneratorFloorTexture.Category.metal.textures.count >= 3)
    }

    @Test("The first nine raw values never change, they are stored as texture ids")
    func rawValuesAreStable() {
        let first: [MapGeneratorFloorTexture] = [.planks, .parquet, .flagstones, .tiles, .marble, .paving, .cobblestone, .earth, .rock]
        #expect(first.map(\.rawValue) == Array(0..<9))
        #expect(MapGeneratorFloorTexture.gravel.rawValue == 9)
    }

    @Test("Every texture has its own id that maps back to it", arguments: MapGeneratorFloorTexture.allCases)
    func idsRoundTrip(_ texture: MapGeneratorFloorTexture) {
        #expect(MapSystemTexture.texture(for: MapSystemTexture.id(of: texture)) == texture)
    }

    @Test("A texture of the app and its accent are never the same")
    func accentsDiffer() {
        for texture in MapGeneratorFloorTexture.allCases {
            #expect(texture.accent != texture)
        }
    }

    @Test("Light wood is lighter than dark wood in the picture", arguments: [(MapGeneratorFloorTexture.lightWood, MapGeneratorFloorTexture.darkWood)])
    @MainActor
    func woodsDiffer(_ pair: (MapGeneratorFloorTexture, MapGeneratorFloorTexture)) throws {
        func brightness(_ texture: MapGeneratorFloorTexture) throws -> Double {
            let image = try #require(MapSystemTexture.image(of: texture))
            let data = try #require(image.dataProvider?.data as Data?)
            let bytes = [UInt8](data)
            let bytesPerPixel = image.bitsPerPixel / 8
            var total = 0.0
            var count = 0.0
            var index = 0
            while index + 2 < bytes.count {
                total += Double(bytes[index]) + Double(bytes[index + 1]) + Double(bytes[index + 2])
                count += 3
                index += bytesPerPixel * 16
            }
            return total / count
        }
        #expect(try brightness(pair.0) > brightness(pair.1) + 30)
    }

    /// Writes the tile of every texture into the folder named by `TEST_RUNNER_MAP_TEXTURE_TILES`, to look at them. Off by default.
    @Test("Pictures of the tiles", .enabled(if: ProcessInfo.processInfo.environment["MAP_TEXTURE_TILES"] != nil))
    @MainActor
    func drawsTiles() throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["MAP_TEXTURE_TILES"]))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for texture in MapGeneratorFloorTexture.allCases {
            let image = try #require(MapSystemTexture.image(of: texture))
            let data = NSMutableData()
            let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            #expect(CGImageDestinationFinalize(destination))
            try (data as Data).write(to: folder.appending(path: "\(texture).png"))
        }
    }
}

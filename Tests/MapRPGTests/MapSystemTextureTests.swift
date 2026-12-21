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

    @Test("The size is part of the id: every texture in every size round-trips, and an id from before the sizes is the standard size")
    func sizesAreInTheId() {
        for texture in MapGeneratorFloorTexture.allCases {
            for size in MapSystemTextureSize.allCases {
                let id = MapSystemTexture.id(of: texture, size: size)
                #expect(MapSystemTexture.texture(for: id) == texture)
                #expect(MapSystemTexture.size(for: id) == size)
            }
            #expect(MapSystemTexture.id(of: texture) == MapSystemTexture.id(of: texture, size: .standard))
        }
        // The id of the first nine textures as saved before the sizes: a 0 in the byte before the number.
        let saved = UUID(uuid: (0x53, 0x59, 0x53, 0x54, 0x45, 0x4D, 0x54, 0x58, 0, 0, 0, 0, 0, 0, 0, 7))
        #expect(MapSystemTexture.texture(for: saved) == .cobblestone)
        #expect(MapSystemTexture.size(for: saved) == .standard)
        #expect(MapSystemTexture.id(of: .cobblestone) == saved)
        let photo = UUID()
        #expect(MapSystemTexture.texture(for: photo) == nil)
        #expect(MapSystemTexture.size(for: photo) == nil)
    }

    @Test("A size is the length of one picture in meters, scaled to the map: a wall is 15 cm thick")
    func sizesScaleWithTheMap() {
        let canvas = CGSize(width: 1500, height: 1000)
        let thickness = Double(MapStructureShape.defaultThickness(forCanvas: canvas))
        let standard = MapStructureShape.textureSide(of: MapSystemTexture.id(of: .stoneBlocks), forCanvas: canvas)
        #expect(abs((standard ?? 0) - thickness / 0.15) < 0.0001, "a meter is a standard picture")
        let huge = MapStructureShape.textureSide(of: MapSystemTexture.id(of: .stoneBlocks, size: .huge), forCanvas: canvas)
        #expect(abs((huge ?? 0) - 4 * (standard ?? 0)) < 0.0001)
        #expect(MapStructureShape.textureSide(of: UUID(), forCanvas: canvas) == nil, "a Photo covers the height of the face")
        #expect(MapStructureShape.textureSide(of: nil, forCanvas: canvas) == nil)
    }

    @Test("A tile is drawn with a pixel to a millimeter, so the 3D table can be looked at close by")
    @MainActor
    func tileIsSharp() {
        #expect(MapSystemTexture.tilePixels >= 1024)
        let image = MapSystemTexture.image(of: .stoneBlocks)
        #expect(image?.width == MapSystemTexture.tilePixels)
        #expect(image?.height == MapSystemTexture.tilePixels)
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

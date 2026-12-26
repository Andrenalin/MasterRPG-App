// @copyright André Trettin

import CoreGraphics
import Foundation
import Testing

@testable import PhotoRPG

@Suite("Photo texture scan")
struct PhotoTextureScanTests {

    /// A repeatable noise bitmap: a surface that looks the same all over.
    private static func noise(side: Int = 96, seed: UInt64 = 7) -> PhotoTexturePixels {
        var state = seed
        return PhotoTexturePixels(width: side, height: side) { _, _ in
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let value = UInt8(80 + (state >> 33) % 90)
            return (value, value &- 10, value &- 20)
        }
    }

    // MARK: Windows

    @Test("Windows are squares inside the photo, the biggest first, and reach its far edges")
    func windowsCoverThePhoto() {
        let rects = PhotoTextureWindows.rects(width: 1280, height: 960)
        #expect(!rects.isEmpty)
        for rect in rects {
            #expect(rect.width == rect.height)
            #expect(rect.minX >= 0 && rect.minY >= 0 && rect.maxX <= 1280 && rect.maxY <= 960)
        }
        #expect(rects.first?.width == 480)
        #expect(rects.contains { $0.maxX == 1280 })
        #expect(rects.contains { $0.maxY == 960 })
    }

    @Test("A photo too small for a window with detail has no windows")
    func tinyPhotoHasNoWindows() {
        #expect(PhotoTextureWindows.rects(width: 200, height: 200).isEmpty)
        #expect(PhotoTextureWindows.rects(width: 0, height: 500).isEmpty)
    }

    @Test("Window starts step along an axis and the last one is flush with the end", arguments: [
        (1000, 400, 300, [0, 300, 600]),
        (800, 400, 400, [0, 400]),
        (400, 400, 300, [0]),
        (900, 400, 300, [0, 300, 500]),
    ])
    func origins(extent: Int, side: Int, step: Int, expected: [Int]) {
        #expect(PhotoTextureWindows.origins(extent: extent, side: side, step: step) == expected)
    }

    // MARK: Match policy

    @Test("A material needs a confident label among the first few")
    func matchPolicy() {
        let wood = [PhotoTextureLabel(identifier: "wood_processed", confidence: 0.8), PhotoTextureLabel(identifier: "table", confidence: 0.1)]
        #expect(PhotoTextureMatchPolicy.match(wood, materials: [.wood])?.material == .wood)
        #expect(PhotoTextureMatchPolicy.match(wood, materials: [.stone, .brick]) == nil)

        let weak = [PhotoTextureLabel(identifier: "brick", confidence: 0.2)]
        #expect(PhotoTextureMatchPolicy.match(weak, materials: [.brick]) == nil)

        let buried = [
            PhotoTextureLabel(identifier: "tavern", confidence: 0.9),
            PhotoTextureLabel(identifier: "person", confidence: 0.8),
            PhotoTextureLabel(identifier: "table", confidence: 0.7),
            PhotoTextureLabel(identifier: "wood_natural", confidence: 0.6),
        ]
        #expect(PhotoTextureMatchPolicy.match(buried, materials: [.wood]) == nil)
    }

    @Test("Rocks and cliffs are stone, sand dunes are sand")
    func visionIdentifiersMapToMaterials() {
        #expect(PhotoTextureMatchPolicy.match([PhotoTextureLabel(identifier: "cliff", confidence: 0.7)], materials: [.stone])?.material == .stone)
        #expect(PhotoTextureMatchPolicy.match([PhotoTextureLabel(identifier: "sand_dune", confidence: 0.7)], materials: [.sand])?.material == .sand)
    }

    // MARK: Seamless tile

    @Test("The tile is the band smaller than the window")
    func tileSize() throws {
        let tile = try #require(PhotoTextureSeamless.tile(from: Self.noise(side: 100), band: 20))
        #expect(tile.width == 80 && tile.height == 80)
        #expect(PhotoTextureSeamless.tile(from: Self.noise(side: 100), band: 0) == nil)
        #expect(PhotoTextureSeamless.tile(from: Self.noise(side: 100), band: 100) == nil)
    }

    @Test("The tile continues itself at its edges where the plain crop has a jump")
    func tileWrapsWithoutSeam() throws {
        // Dark on the left, bright on the right: cropped plainly, a repeat would jump at every seam.
        let ramp = PhotoTexturePixels(width: 100, height: 100) { x, y in
            let value = UInt8(x * 2)
            let other = UInt8(y * 2)
            return (value, other, 100)
        }
        let tile = try #require(PhotoTextureSeamless.tile(from: ramp, band: 20))
        for y in [0, 10, 40, 79] {
            let left = tile.rgb(0, y)
            let right = tile.rgb(79, y)
            #expect(abs(left.red - right.red) < 0.03)
        }
        for x in [0, 10, 40, 79] {
            let top = tile.rgb(x, 0)
            let bottom = tile.rgb(x, 79)
            #expect(abs(top.green - bottom.green) < 0.03)
        }
        // The plain crop of the same size has the jump.
        #expect(abs(ramp.rgb(0, 40).red - ramp.rgb(79, 40).red) > 0.5)
    }

    @Test("Away from the band the tile is the window itself")
    func tileKeepsTheInside() throws {
        let source = Self.noise(side: 100)
        let tile = try #require(PhotoTextureSeamless.tile(from: source, band: 20))
        for (x, y) in [(20, 20), (50, 60), (79, 79)] {
            #expect(tile.rgb(x, y) == source.rgb(x, y))
        }
    }

    @Test("The fade goes from the far pixel at the edge to the pixel itself at the end of the band")
    func fadeWeights() {
        #expect(PhotoTextureSeamless.weight(position: 0, band: 20) == 0)
        #expect(PhotoTextureSeamless.weight(position: 20, band: 20) == 1)
        #expect(abs(PhotoTextureSeamless.weight(position: 10, band: 20) - 0.5) < 0.001)
    }

    // MARK: Quality

    @Test("A surface that looks the same all over passes")
    func surfacePasses() {
        #expect(PhotoTextureQuality.isSurface(Self.noise()))
    }

    @Test("A surface with little contrast, such as stained wood, still passes")
    func subtleSurfacePasses() {
        var state: UInt64 = 3
        let subtle = PhotoTexturePixels(width: 64, height: 64) { _, _ in
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let value = UInt8(100 + (state >> 33) % 12)
            return (value, value, value)
        }
        #expect(PhotoTextureQuality.isSurface(subtle))
    }

    @Test("A gentle gradient of light across a surface still passes")
    func lightingGradientPasses() {
        var state: UInt64 = 5
        let lit = PhotoTexturePixels(width: 64, height: 64) { x, _ in
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let value = UInt8(100 + x / 2 + Int((state >> 33) % 40))
            return (value, value, value)
        }
        #expect(PhotoTextureQuality.isSurface(lit))
    }

    @Test("A flat piece has no texture to tile")
    func flatFails() {
        let flat = PhotoTexturePixels(width: 64, height: 64) { _, _ in (120, 120, 120) }
        #expect(PhotoTextureQuality.homogeneity(of: flat) == 0)
        #expect(!PhotoTextureQuality.isSurface(flat))
    }

    @Test("An edge across the piece is no surface")
    func edgeFails() {
        let edge = PhotoTexturePixels(width: 64, height: 64) { x, _ in x < 32 ? (20, 20, 20) : (230, 230, 230) }
        #expect(!PhotoTextureQuality.isSurface(edge))
    }

    @Test("A busy object on a quiet background is no surface")
    func objectFails() {
        let noise = Self.noise(side: 64)
        let object = PhotoTexturePixels(width: 64, height: 64) { x, y in
            if x < 24 && y < 24 {
                let pixel = noise.rgb(x, y)
                return (UInt8(pixel.red * 255), UInt8(pixel.green * 255), UInt8(pixel.blue * 255))
            }
            return (120, 110, 100)
        }
        #expect(!PhotoTextureQuality.isSurface(object))
    }

    // MARK: Signature

    @Test("The same tile is the same texture, another one is not")
    func signatures() {
        let first = PhotoTextureSignature(Self.noise(seed: 1))
        #expect(first.isSameTexture(as: PhotoTextureSignature(Self.noise(seed: 1))))

        let other = PhotoTextureSignature(bits: ~first.bits, red: first.red, green: first.green, blue: first.blue)
        #expect(!first.isSameTexture(as: other))

        let tinted = PhotoTextureSignature(bits: first.bits, red: first.red + 0.3, green: first.green, blue: first.blue)
        #expect(!first.isSameTexture(as: tinted))
    }

    // MARK: History

    @MainActor
    @Test("The history keeps the photos a scan read")
    func history() throws {
        let suite = "PhotoTextureScanTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = PhotoTextureScanHistory(defaults: defaults, key: "photos")
        #expect(history.photoIds.isEmpty)

        let first = UUID(), second = UUID()
        history.record([first])
        history.record([second, first])
        #expect(history.photoIds == [first, second])

        history.reset()
        #expect(history.photoIds.isEmpty)
    }

    // MARK: Bitmaps

    @Test("A bitmap survives the trip to a picture and back, and encodes as a JPEG")
    func bitmapRoundTrip() throws {
        let source = PhotoTexturePixels(width: 40, height: 30) { x, y in (UInt8(x * 6), UInt8(y * 8), 90) }
        let image = try #require(source.cgImage())
        #expect(image.width == 40 && image.height == 30)
        let back = try #require(PhotoTexturePixels(image: image, width: 40, height: 30))
        #expect(back == source)

        let jpeg = try #require(source.jpegData())
        #expect(jpeg.starts(with: [0xFF, 0xD8]))
    }

    // MARK: Scanner

    @Test("A flat photo gives no tiles")
    func flatPhotoHasNoHits() async throws {
        let flat = PhotoTexturePixels(width: 400, height: 400) { _, _ in (128, 128, 128) }
        let image = try #require(flat.cgImage())
        let hits = await PhotoTextureScanner.scan(image, materials: Set(PhotoTextureMaterial.allCases))
        #expect(hits.isEmpty)
    }

    @Test("A surface the classifier knows becomes a tile with its picture")
    func surfaceBecomesATile() async throws {
        let image = try #require(Self.noise(side: 400).cgImage())

        let hits = await PhotoTextureScanner.scan(image, materials: [.wood, .stone]) { _ in
            [PhotoTextureLabel(identifier: "wood_processed", confidence: 0.9)]
        }

        let hit = try #require(hits.first)
        #expect(hits.count == 1, "one tile per material, the best window")
        #expect(hit.material == .wood)
        #expect(hit.confidence == 0.9)
        #expect(hit.score > 0 && hit.score <= 0.9)
        #expect(hit.jpeg.starts(with: [0xFF, 0xD8]))
        #expect(hit.preview.width == PhotoTextureScanner.previewSide)
        #expect(hit.preview.height == PhotoTextureScanner.previewSide)
    }

    @Test("A surface of no wanted material, or one that cannot be classified, gives no tiles")
    func unwantedOrUnknownSurface() async throws {
        let image = try #require(Self.noise(side: 400).cgImage())

        let unwanted = await PhotoTextureScanner.scan(image, materials: [.stone]) { _ in
            [PhotoTextureLabel(identifier: "wood_processed", confidence: 0.9)]
        }
        let unknown = await PhotoTextureScanner.scan(image, materials: [.stone]) { _ in nil }

        #expect(unwanted.isEmpty)
        #expect(unknown.isEmpty)
    }

    @Test("Without a material to look for nothing is scanned")
    func noMaterials() async throws {
        let image = try #require(Self.noise(side: 400).cgImage())
        #expect(await PhotoTextureScanner.scan(image, materials: []).isEmpty)
    }
}

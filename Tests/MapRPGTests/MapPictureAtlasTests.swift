// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import CoreRPG
import Foundation
import PhotoRPG
import Testing

@testable import MapRPG

/// "Add Maps from Files": where pictures lie on an overview map, and which map's frame each goes behind.
@Suite("Maps from pictures")
struct MapPictureAtlasTests {
    /// Land of many sizes and shades on water, the same every time.
    static func overview(width: Int = 800, height: Int = 600) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(red: 0.2, green: 0.3, blue: 0.55, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        var state: UInt64 = 7
        func next(_ limit: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(limit))
        }
        for _ in 0..<260 {
            let shade = Double(next(100)) / 250
            context.setFillColor(red: 0.45 + shade, green: 0.55 + shade / 2, blue: 0.2, alpha: 1)
            let side = 12 + next(70)
            context.fillEllipse(in: CGRect(x: next(width) - side / 2, y: next(height) - side / 2, width: side, height: 12 + next(70)))
        }
        return try #require(context.makeImage())
    }

    /// The part `rect` (fractions, from the upper left) of `image`, drawn `width` pixels wide.
    static func part(_ rect: CGRect, of image: CGImage, width: Int) throws -> CGImage {
        let pixels = CGRect(
            x: rect.minX * Double(image.width), y: rect.minY * Double(image.height),
            width: rect.width * Double(image.width), height: rect.height * Double(image.height)
        )
        let cut = try #require(image.cropping(to: pixels.integral))
        let height = width * cut.height / cut.width
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.draw(cut, in: CGRect(x: 0, y: 0, width: width, height: height))
        return try #require(context.makeImage())
    }

    static func picture(_ name: String, _ rect: CGRect?, width: Int = 1000, score: Double = 0.95) -> MapAtlasPicture {
        MapAtlasPicture(name: name, pixelWidth: width, match: rect.map { MapPictureMatch(rect: $0, score: score) })
    }

    // MARK: - Locating

    @Test("A part of the map is found at its place and size, however large it is drawn", arguments: [
        CGRect(x: 0.5, y: 0.3, width: 0.36, height: 0.3),
        CGRect(x: 0.1, y: 0.55, width: 0.15, height: 0.18),
        CGRect(x: 0.62, y: 0.1, width: 0.08, height: 0.09)
    ])
    func locates(rect: CGRect) async throws {
        let map = try Self.overview()
        let locator = try #require(MapPictureLocator(map: map))

        let match = try #require(await locator.locate(try Self.part(rect, of: map, width: 900)))

        #expect(match.isFound)
        #expect(abs(match.rect.minX - rect.minX) < 0.012)
        #expect(abs(match.rect.minY - rect.minY) < 0.012)
        #expect(abs(match.rect.width - rect.width) < 0.012)
        #expect(abs(match.rect.height - rect.height) < 0.012)
    }

    @Test("A gray drawing is not looked for on a colored map")
    func skipsDrawings() async throws {
        let map = try Self.overview()
        let context = try #require(CGContext(
            data: nil, width: 300, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(gray: 0.4, alpha: 1)
        context.fillEllipse(in: CGRect(x: 40, y: 20, width: 180, height: 160))
        let locator = try #require(MapPictureLocator(map: map))

        #expect(await locator.locate(try #require(context.makeImage())) == nil)
    }

    // MARK: - Sorting

    @Test("The sharper of two pictures of the same ground becomes the map; drawings and pictures not found are left out")
    func entries() {
        let rect = CGRect(x: 0.2, y: 0.2, width: 0.2, height: 0.2)
        let soft = Self.picture("Page", rect.offsetBy(dx: 0.002, dy: 0), width: 800)
        let sharp = Self.picture("Picture", rect, width: 2000)
        let lost = Self.picture("Lost", rect.offsetBy(dx: 0.5, dy: 0.5), score: 0.5)
        let drawing = Self.picture("Drawing", nil)

        let entries = MapPictureAtlas.entries(for: [soft, sharp, lost, drawing], existing: [])

        #expect(entries.map(\.status) == [.sameArea(as: "Picture"), .placed, .notFound, .illustration])
        #expect(entries.map(\.isIncluded) == [false, true, false, false])
        #expect(entries.map(\.canBeIncluded) == [true, true, false, false])
    }

    @Test("Ground that has a map already is not made a second time")
    func existingGround() {
        let rect = CGRect(x: 0.2, y: 0.2, width: 0.2, height: 0.2)

        let entries = MapPictureAtlas.entries(
            for: [Self.picture("Again", rect)], existing: [MapAtlasRegion(mapId: UUID(), name: "Vandria", rect: rect)]
        )

        #expect(entries.first?.status == .sameArea(as: "Vandria"))
    }

    @Test("Each map lies behind a frame of the smallest map that shows all of it, the larger ones made first")
    func nesting() {
        let town = Self.picture("Town", CGRect(x: 0.6, y: 0.4, width: 0.05, height: 0.05))
        let country = Self.picture("Country", CGRect(x: 0.5, y: 0.3, width: 0.4, height: 0.3))
        let valley = Self.picture("Valley", CGRect(x: 0.55, y: 0.35, width: 0.2, height: 0.15))
        let elsewhere = Self.picture("Elsewhere", CGRect(x: 0.05, y: 0.05, width: 0.2, height: 0.2))
        let entries = MapPictureAtlas.entries(for: [town, country, valley, elsewhere], existing: [])

        let steps = MapPictureAtlas.steps(for: entries, existing: [])

        #expect(steps.map(\.pictureId) == [country.id, elsewhere.id, valley.id, town.id])
        #expect(steps.map(\.parent) == [.overview, .overview, .picture(country.id), .picture(valley.id)])
        // In fractions of the parent: the town starts a quarter into the valley.
        #expect(abs(steps[3].rect.minX - 0.25) < 0.0001)
        #expect(abs(steps[3].rect.width - 0.25) < 0.0001)
    }

    @Test("A map already there can be the parent of a new one")
    func nestingInExisting() {
        let mapId = UUID()
        let town = Self.picture("Town", CGRect(x: 0.6, y: 0.4, width: 0.05, height: 0.05))
        let region = MapAtlasRegion(mapId: mapId, name: "Country", rect: CGRect(x: 0.5, y: 0.3, width: 0.4, height: 0.3))

        let steps = MapPictureAtlas.steps(for: MapPictureAtlas.entries(for: [town], existing: [region]), existing: [region])

        #expect(steps.first?.parent == .map(mapId))
    }

    // MARK: - Names

    @Test("Books of a series are called by the end of their names, which tells them apart")
    func shortNames() {
        #expect(MapPictureAtlas.shortNames(for: ["CaeraSLPaket01KartenwerkOst", "CaeraSLPaket02KartenwerkWest"]) == ["Ost", "West"])
        #expect(MapPictureAtlas.shortNames(for: ["World Atlas"]) == ["World Atlas"])
        #expect(MapPictureAtlas.shortNames(for: ["the_complete_map_book_v2"]) == ["book v2"])
        // Alike at the end: the full names stay.
        let alike = ["Northern Realms Maps", "Southern Realms Maps"]
        #expect(MapPictureAtlas.shortNames(for: alike) == alike)
    }

    // MARK: - Saving

    @MainActor
    @Test("The maps are made behind frames, a town behind a frame of its country, and are read back as placed")
    func saves() async throws {
        let root = try await MockRoot.importTestData()
        let overviewId = UUID()
        root.itemController.replace(model: MapModel(id: overviewId, name: "Caera", description: "", degrees: 0), isInsert: true, forceSave: true)
        let country = Self.picture("Country", CGRect(x: 0.5, y: 0.3, width: 0.4, height: 0.3))
        let town = Self.picture("Town", CGRect(x: 0.6, y: 0.4, width: 0.1, height: 0.075))
        let steps = MapPictureAtlas.steps(for: MapPictureAtlas.entries(for: [town, country], existing: []), existing: [])
        let data = try MapPdfImportTests.jpegData()
        let names = [country.id: country.name, town.id: town.name]

        var framedAfterFirst: Int?
        let made = await root.saveAtlas(steps, overviewId: overviewId) { id in
            names[id].map { ($0, data) }
        } progress: { done in
            // The frame is written with its map, not after the last one.
            if done == 1 { framedAfterFirst = root.storedRecord(of: overviewId)?.areas?.count }
        }

        #expect(made.count == 2)
        #expect(framedAfterFirst == 1)
        let regions = await root.atlasRegions(of: overviewId)
        #expect(regions.map(\.name).sorted() == ["Country", "Town"])
        #expect(regions.count { $0.canHoldMaps } == 2)
        let found = try #require(regions.first { $0.name == "Town" })
        #expect(abs(found.rect.minX - 0.6) < 0.0001)
        #expect(abs(found.rect.width - 0.1) < 0.0001)
        #expect(root.storedRecord(of: overviewId)?.areas?.count == 1)
        #expect(root.storedRecord(of: made[0])?.areas?.count == 1)
        #expect(root.storedRecord(of: made[1])?.parentMapId == made[0])
    }
}
#endif

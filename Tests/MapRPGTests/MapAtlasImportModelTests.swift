// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import CoreRPG
import Foundation
import ImageIO
import PhotoRPG
import Testing
import UniformTypeIdentifiers

@testable import MapRPG

/// "Add Maps from Files": the steps of the import and each way it can end.
@MainActor
@Suite("Maps from pictures: the import")
struct MapAtlasImportModelTests {
    private struct Fixture {
        let root: MapRootModel
        let model: MapAtlasImportModel
        let overviewId: UUID
        /// A file with a part of the overview map's picture.
        let part: URL
    }

    private func jpeg(_ image: CGImage) throws -> Data {
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        try #require(CGImageDestinationFinalize(destination))
        return output as Data
    }

    private func makeFixture(hasPicture: Bool = true) async throws -> Fixture {
        let root = try await MockRoot.importTestData()
        let overview = try MapPictureAtlasTests.overview()
        var photoId: UUID?
        if hasPicture {
            let added = try #require(await root.photoRoot.addPhoto(data: try jpeg(overview), name: "Caera"))
            photoId = added
        }
        let overviewId = UUID()
        root.itemController.replace(
            model: MapModel(id: overviewId, name: "Caera", description: "", photoId: photoId, degrees: 0),
            isInsert: true, forceSave: true
        )
        let part = URL.temporaryDirectory.appending(path: "Vandria-\(UUID().uuidString).jpg")
        let cut = try MapPictureAtlasTests.part(CGRect(x: 0.5, y: 0.3, width: 0.36, height: 0.3), of: overview, width: 900)
        try jpeg(cut).write(to: part)
        return Fixture(root: root, model: MapAtlasImportModel(root: root), overviewId: overviewId, part: part)
    }

    @Test("A map without a picture cannot be the overview")
    func noOverview() async throws {
        let fixture = try await makeFixture(hasPicture: false)

        await fixture.model.read(mapId: fixture.overviewId, urls: [fixture.part])

        #expect(fixture.model.phase == .failed(.noOverview))
    }

    @Test("Files without a picture end the import with their own message")
    func noPictures() async throws {
        let fixture = try await makeFixture()

        await fixture.model.read(mapId: fixture.overviewId, urls: [URL.temporaryDirectory.appending(path: "missing.jpg")])

        #expect(fixture.model.phase == .failed(.noPictures))
    }

    @Test("A map whose typed name was emptied keeps the name of its file")
    func emptiedName() async throws {
        let fixture = try await makeFixture()
        await fixture.model.read(mapId: fixture.overviewId, urls: [fixture.part])
        try #require(fixture.model.phase == .review)
        try #require(fixture.model.entries.count == 1)
        fixture.model.entries[0].picture.name = "  "
        fixture.model.entries[0].isIncluded = true

        await fixture.model.save()

        #expect(fixture.model.phase == .finished(count: 1, overview: "Caera"))
        let regions = await fixture.root.atlasRegions(of: fixture.overviewId)
        #expect(regions.map(\.name) == [fixture.part.deletingPathExtension().lastPathComponent])
    }

    @Test("Pictures that cannot be saved end the import with their own message")
    func notSaved() async throws {
        let fixture = try await makeFixture()
        await fixture.model.read(mapId: fixture.overviewId, urls: [fixture.part])
        try #require(fixture.model.entries.count == 1)
        fixture.model.entries[0].isIncluded = true
        // A picture without a file.
        fixture.model.entries[0].picture.id = UUID()

        await fixture.model.save()

        #expect(fixture.model.phase == .failed(.notSaved))
    }

    @Test("A second start while the files are read changes nothing")
    func startWhileBusy() async throws {
        let fixture = try await makeFixture()
        fixture.model.start(mapId: fixture.overviewId, urls: [fixture.part])

        // A map that does not exist: an import that took this would fail for want of an overview.
        fixture.model.start(mapId: UUID(), urls: [fixture.part])

        #expect(await awaitCondition { fixture.model.phase != .reading })
        #expect(fixture.model.phase == .review)
    }

    @Test("An import cancelled at once stays ended")
    func cancelledWhileReading() async throws {
        let fixture = try await makeFixture()
        fixture.model.start(mapId: fixture.overviewId, urls: [fixture.part])
        #expect(fixture.model.phase == .reading)

        fixture.model.cancel()

        #expect(fixture.model.phase == .idle)
        #expect(await conditionHolds { fixture.model.phase == .idle })
    }

    @Test("Cancel while saving makes no further map and closes the sheet")
    func cancelledWhileSaving() async throws {
        let fixture = try await makeFixture()
        await fixture.model.read(mapId: fixture.overviewId, urls: [fixture.part])
        try #require(fixture.model.entries.count == 1)
        fixture.model.entries[0].isIncluded = true

        fixture.model.create()
        #expect(fixture.model.phase == .saving)
        fixture.model.cancel()

        #expect(await awaitCondition { fixture.model.phase == .idle })
        #expect(await fixture.root.atlasRegions(of: fixture.overviewId).isEmpty)
    }
}
#endif

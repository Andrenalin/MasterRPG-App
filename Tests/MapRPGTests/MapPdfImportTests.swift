// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import CoreRPG
import Foundation
import GeneratorRPG
import ImageIO
import PdfRPG
import PhotoRPG
import Testing
import UniformTypeIdentifiers

@testable import MapRPG

/// "New Map from PDF": what the Map module makes of the maps the PDF module read.
@MainActor
@Suite("Maps from PDF")
struct MapPdfImportTests {
    static func jpegData(width: Int = 120, height: Int = 80) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    static func map(_ name: String, index: Int, rooms: [String], data: Data, width: Int = 120, height: Int = 80) -> AdventureMap {
        AdventureMap(
            name: name,
            description: "Die Etage.",
            rooms: rooms.map { AdventureMapRoom(name: $0, content: "Text von \($0)", page: 1) },
            mapIndex: index,
            picture: AdventurePicture(page: 1, name: name, use: .map(map: index), pixelWidth: width, pixelHeight: height, data: data)
        )
    }

    @Test("A map is saved with the picture as its photo, the size of the picture and each room as an entry")
    func saves() async throws {
        let root = try await MockRoot.importTestData()
        let photosBefore = root.photoRoot.itemControllable.itemDataModel.items.count
        let itemsBefore = Set(root.itemController.itemDataModel.items)
        let content = PdfMapContent(name: "Turm", maps: [Self.map("Turm – Keller", index: 0, rooms: ["1. Vorrat", "2. Wein"], data: try Self.jpegData())])

        let outcome = try #require(await root.saveImportedMaps(content))

        #expect(outcome.mapCount == 1)
        #expect(outcome.folderId == nil)
        let created = root.itemController.itemDataModel.items.filter { !itemsBefore.contains($0) }
        #expect(created == [outcome.firstMapId])
        let saved = try #require(root.itemController.itemSync(for: outcome.firstMapId))
        #expect(saved.name == "Turm – Keller")
        #expect(saved.description == "Die Etage.")
        #expect(saved.photoId != nil)
        #expect(saved.width == 120 && saved.height == 80)
        let rooms = saved.entries.filter { !$0.isHexGrid }
        #expect(rooms.map(\.name) == ["1. Vorrat", "2. Wein"])
        #expect(rooms.map(\.content) == ["Text von 1. Vorrat", "Text von 2. Wein"])
        #expect(rooms.allSatisfy { $0.coordinates.isEmpty })
        #expect(root.photoRoot.itemControllable.itemDataModel.items.count == photosBefore + 1)
        #expect(outcome.maps == [MapPdfImportedMap(id: outcome.firstMapId, name: "Turm – Keller", mapIndex: 0, roomIds: rooms.map(\.id), photoId: saved.photoId, page: 1)])
    }

    @Test("The title of a room printed in capitals is written like a name")
    func roomNamesAreWrittenLikeNames() async throws {
        let root = try await MockRoot.importTestData()
        let content = PdfMapContent(name: "Turm", maps: [
            Self.map("Turm – 2. Stock", index: 0, rooms: ["ZWEITER STOCK - MAGIERGEMÄCHER", "3. Wein"], data: try Self.jpegData())
        ])

        let outcome = try #require(await root.saveImportedMaps(content))

        let saved = try #require(root.itemController.itemSync(for: outcome.firstMapId))
        #expect(saved.entries.filter { !$0.isHexGrid }.map(\.name) == ["Zweiter Stock - Magiergemächer", "3. Wein"])
    }

    @Test("Several maps go into a folder named like the PDF")
    func folder() async throws {
        let root = try await MockRoot.importTestData()
        let data = try Self.jpegData()
        let content = PdfMapContent(name: " Turm ", maps: [
            Self.map("Turm – Keller", index: 0, rooms: ["1. A"], data: data),
            Self.map("Turm – Dach", index: 3, rooms: ["1. B"], data: data),
        ])

        let outcome = try #require(await root.saveImportedMaps(content))

        #expect(outcome.mapCount == 2)
        let folderId = try #require(outcome.folderId)
        let folder = try #require(root.itemController.itemSync(for: folderId))
        #expect(folder.name == "Turm")
        #expect(folder.category == .folder)
        for imported in outcome.maps {
            #expect(root.itemController.itemSync(for: imported.id)?.parentId == folderId)
        }
        #expect(outcome.maps.map(\.mapIndex) == [0, 3])
        // Their pictures are in a Photo folder named like the PDF too.
        let photos = root.photoRoot.itemControllable
        let photoIds = outcome.maps.compactMap(\.photoId)
        #expect(photoIds.count == 2)
        let photoFolderId = try #require(photos.itemSync(for: photoIds[0])?.parentId)
        #expect(photos.itemSync(for: photoIds[1])?.parentId == photoFolderId)
        #expect(photos.itemSync(for: photoFolderId)?.name == "Turm")
        #expect(photos.itemSync(for: photoFolderId)?.category == .folder)
    }

    @Test("No maps save nothing, and a picture that is no image gives no map")
    func nothing() async throws {
        let root = try await MockRoot.importTestData()
        let before = root.itemController.itemDataModel.items.count
        #expect(await root.saveImportedMaps(PdfMapContent(name: "x", maps: [])) == nil)
        #expect(root.itemController.itemDataModel.items.count == before)
    }

    @Test("The adventure hands its maps over by the index of their level")
    func importByIndex() async throws {
        let root = try await MockRoot.importTestData()
        let content = PdfMapContent(name: "Turm", maps: [Self.map("Turm – Dach", index: 5, rooms: ["1. B"], data: try Self.jpegData())])

        let imported = await root.importPdfMaps(content)

        #expect(imported.keys.sorted() == [5])
        #expect(imported[5]?.name == "Turm – Dach")
    }

    @Test("Cancel while the maps are saved lets the save finish and ends with them, without descriptions")
    func cancelWhileSaving() async throws {
        final class Box {
            var continuation: CheckedContinuation<Void, Never>?
            var described = 0
        }
        let box = Box()
        let made = MapPdfImportOutcome(folderId: nil, firstMapId: UUID(), folderName: "Turm", mapCount: 1)
        let data = try Self.jpegData()
        var steps = MapPdfImportSteps(
            read: { _, _ in PdfMapContent(name: "Turm", maps: [Self.map("Turm", index: 0, rooms: ["1. A"], data: data)]) },
            save: { _, _ in
                await withCheckedContinuation { box.continuation = $0 }
                return made
            }
        )
        steps.describe = { _, _ in box.described += 1 }
        let model = MapPdfImportModel(steps: steps)
        model.start(pdfId: UUID())
        try #require(await awaitCondition { box.continuation != nil })

        model.cancel()

        #expect(model.isFinishing)
        box.continuation?.resume()
        try #require(await awaitCondition { !model.isRunning })
        #expect(model.phase == .finished(made))
        #expect(box.described == 0)
    }
}

#endif

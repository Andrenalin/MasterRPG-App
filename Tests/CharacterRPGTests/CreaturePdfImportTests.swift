// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

import CoreGraphics
import CoreRPG
import Foundation
import GeneratorRPG
import ImageIO
import PdfRPG
import PhotoRPG
import RPGResourcesDebug
import Testing
import UniformTypeIdentifiers

@testable import CharacterRPG

/// "New Monsters & NPCs from PDF": the stat blocks of a PDF become Characters, by the reader that "New Adventure from PDF"
/// uses too.
@MainActor
@Suite("Monsters and NPCs from PDF")
struct CreaturePdfImportTests {
    // MARK: - Fixtures

    static func creature(_ segment: Int, _ name: String?, page: Int = 1, values: [(String, String)], description: String = "") -> AdventureCharacter {
        let entries = values.map { CharacterImportResult.Entry(name: $0.0, kind: Int($0.1) == nil ? .text : .number, value: $0.1, diceId: nil) }
        let result = CharacterImportResult(sections: [CharacterImportResult.Section(id: UUID(), title: "", entries: entries)], pendingDice: [])
        return AdventureCharacter(segmentIndex: segment, name: name, sectionIndex: segment, page: page, result: result, description: description)
    }

    static func pngData(width: Int = 40, height: Int = 40) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    final class Recorder {
        var saved = 0
    }

    static func steps(recorder: Recorder, creatures: [AdventureCharacter], wait: Bool = false) -> CreaturePdfImportSteps {
        CreaturePdfImportSteps(
            read: { _, progress in
                progress(AdventurePdfProgress(step: .readingText, completed: 1, total: 4))
                if wait { try await Task.sleep(for: .seconds(30)) }
                return PdfCreatureContent(name: "Bestiarium", creatures: creatures)
            },
            save: { content, _ in
                recorder.saved += 1
                let imported = content.creatures.map { CharacterPdfImportedCreature(id: UUID(), name: $0.name ?? "", segmentIndex: $0.segmentIndex) }
                guard let first = imported.first else { return nil }
                return CreaturePdfImportOutcome(folderId: nil, firstCharacterId: first.id, folderName: content.name, creatures: imported)
            }
        )
    }

    // MARK: - Model

    @Test("The PDF is chosen, its sheet closes, then the import runs and tells what it made")
    func run() async throws {
        let recorder = Recorder()
        let model = CreaturePdfImportModel(steps: Self.steps(recorder: recorder, creatures: [Self.creature(0, "Wolf", values: [("KÖR", "5")])]))

        model.begin()
        #expect(model.isChoosing)
        model.choosePdf(UUID())
        #expect(!model.isChoosing)
        // The import waits until the sheet that closes has been dismissed.
        #expect(!model.isRunning)
        model.sheetDidDismiss()
        #expect(model.isRunning)
        try #require(await awaitCondition { !model.isRunning })

        guard case .finished(let outcome) = model.phase else {
            Issue.record("expected finished, got \(model.phase)")
            return
        }
        #expect(outcome.count == 1)
        #expect(outcome.creatures.first?.name == "Wolf")
        #expect(recorder.saved == 1)
    }

    @Test("A PDF without stat blocks saves nothing and says what a stat block is")
    func noStatBlocks() async throws {
        let recorder = Recorder()
        let model = CreaturePdfImportModel(steps: Self.steps(recorder: recorder, creatures: []))

        model.start(pdfId: UUID())
        try #require(await awaitCondition { !model.isRunning })

        guard case .failed(let message) = model.phase else {
            Issue.record("expected failed, got \(model.phase)")
            return
        }
        #expect(message.contains("KÖR: 8"))
        #expect(recorder.saved == 0)
    }

    @Test("Cancel while the PDF is read saves nothing")
    func cancel() async throws {
        let recorder = Recorder()
        let model = CreaturePdfImportModel(steps: Self.steps(recorder: recorder, creatures: [Self.creature(0, "Wolf", values: [("KÖR", "5")])], wait: true))

        model.start(pdfId: UUID())
        try #require(await awaitCondition { model.progress != nil })
        #expect(model.detail != nil)
        model.cancel()

        #expect(model.phase == .idle)
        #expect(recorder.saved == 0)
    }

    // MARK: - Save

    @Test("Each stat block is a Character in a folder named like the PDF; a creature nothing names is named after its page")
    func saves() async throws {
        let root = try await MockRoot.importTestData()
        let portrait = try Self.pngData()
        let content = PdfCreatureContent(
            name: " Der Turm ",
            creatures: [
                Self.creature(2, "Wolf", values: [("KÖR", "5"), ("Talente", "Witterung I")], description: "Ein grauer Wolf."),
                Self.creature(7, nil, page: 4, values: [("KÖR", "12")]),
            ],
            portraits: [2: AdventurePicture(page: 1, name: "Der Turm – Wolf", use: .character(segment: 2), pixelWidth: 40, pixelHeight: 40, data: portrait)]
        )
        let before = Set(root.itemController.itemDataModel.items)

        let outcome = try #require(await root.saveImportedCreatures(content))

        #expect(outcome.count == 2)
        #expect(outcome.creatures.map(\.segmentIndex) == [2, 7])
        #expect(outcome.folderName == "Der Turm")
        let folderId = try #require(outcome.folderId)
        let wolf = try #require(root.itemController.itemSync(for: outcome.firstCharacterId))
        #expect(wolf.name == "Wolf")
        #expect(wolf.description == "Ein grauer Wolf.")
        #expect(wolf.entries.map(\.name) == ["KÖR", "Talente"])
        #expect(wolf.photoId != nil)
        #expect(wolf.parentId == folderId)
        let unnamed = try #require(root.itemController.itemSync(for: outcome.creatures[1].id))
        #expect(unnamed.name.contains("4"), "\(unnamed.name)")
        #expect(unnamed.name != "")
        #expect(unnamed.photoId == nil)
        // The folder and the two Characters.
        #expect(root.itemController.itemDataModel.items.filter { !before.contains($0) }.count == 3)
    }

    @Test("The portraits go into a Photo folder named like the PDF; for an Adventure they are left to the Adventure")
    func portraitFolder() async throws {
        let data = try Self.pngData()
        func content() -> PdfCreatureContent {
            PdfCreatureContent(
                name: "Bestiarium",
                creatures: [Self.creature(1, "Wolf", values: [("KÖR", "5"), ("AGI", "7")]), Self.creature(2, "Bär", values: [("KÖR", "9"), ("AGI", "4")])],
                portraits: [
                    1: AdventurePicture(page: 1, name: "Bestiarium – Wolf", use: .character(segment: 1), pixelWidth: 40, pixelHeight: 40, data: data),
                    2: AdventurePicture(page: 1, name: "Bestiarium – Bär", use: .character(segment: 2), pixelWidth: 40, pixelHeight: 40, data: data),
                ]
            )
        }
        let root = try await MockRoot.importTestData()
        let photos = root.photoRoot.itemControllable

        let outcome = try #require(await root.saveImportedCreatures(content()))

        let photoIds = outcome.creatures.compactMap(\.photoId)
        #expect(photoIds.count == 2)
        let folderId = try #require(photos.itemSync(for: photoIds[0])?.parentId)
        #expect(photos.itemSync(for: photoIds[1])?.parentId == folderId)
        #expect(photos.itemSync(for: folderId)?.name == "Bestiarium")
        #expect(photos.itemSync(for: folderId)?.category == .folder)

        let forAdventure = await root.importPdfCreatures(content())
        #expect(forAdventure.values.compactMap(\.photoId).count == 2)
        #expect(forAdventure.values.allSatisfy { $0.photoId.flatMap { photos.itemSync(for: $0)?.parentId } == nil })
    }

    @Test("Another import gets the Character of each stat block by the index of its block")
    func importForAdventure() async throws {
        let root = try await MockRoot.importTestData()
        let content = PdfCreatureContent(name: "Turm", creatures: [Self.creature(5, "Oger", values: [("KÖR", "12")])])

        let saved = await root.importPdfCreatures(content)

        let ogre = try #require(saved[5])
        #expect(ogre.name == "Oger")
        // One Character needs no folder.
        #expect(root.itemController.itemSync(for: ogre.id)?.parentId == nil)
        #expect(await root.importPdfCreatures(PdfCreatureContent(name: "Leer", creatures: [])).isEmpty)
    }

    // MARK: - Real PDF

    /// The whole run from the PDF item: the PDF of the Sturmrufer export is imported as a PDF item, read by
    /// `PdfRootModel.creatureContent` (with Vision) and saved.
    @Test("The Sturmrufer PDF gives its Luftelementardiener and Drachenwelpe as Characters with values")
    func sturmrufer() async throws {
        let root = try await MockRoot.importTestData()
        let url = try #require(ResourcesDebug.adventurePdfFixtureUrl(named: "Der Turm des Sturmrufer"))
        let pdfsBefore = Set(root.pdfRoot.itemControllable.itemDataModel.items)
        _ = try await root.pdfRoot.importControllable.importUrl(from: url).value
        let pdfController = root.pdfRoot.itemControllable
        let pdfId = try #require(pdfController.itemDataModel.items.first { !pdfsBefore.contains($0) && pdfController.itemSync(for: $0)?.category != .folder })

        let content = try await root.creaturePdfImportSteps.read(pdfId) { _ in }
        let outcome = try #require(await root.saveImportedCreatures(content))

        let characters = outcome.creatures.compactMap { root.itemController.itemSync(for: $0.id) }
        let names = characters.map(\.name)
        #expect((2...3).contains(characters.count), "\(names)")
        #expect(names.contains { $0.localizedStandardContains("Luftelementardiener") }, "\(names)")
        #expect(names.contains { $0.localizedStandardContains("Drachenwelpe") }, "\(names)")
        for character in characters {
            #expect(character.entries.contains { $0.name.localizedStandardContains("KÖR") }, "\(character.name) has no KÖR")
            #expect(character.parentId == outcome.folderId)
        }
    }
}

#endif

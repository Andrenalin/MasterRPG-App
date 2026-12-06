// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import CoreRPG
import DiceRPG
import Foundation
import GeneratorRPG
import ImageIO
import UniformTypeIdentifiers
import PdfRPG
import PhotoRPG
import RPGResourcesDebug
import TableRPG
import Testing

@testable import CharacterRPG

// MARK: - Fixtures

@MainActor
private enum PdfImportFixture {
    static func value(_ name: String, _ value: String = "", type: ValueEntryModel.ValueType = .text, diceId: UUID? = nil) -> ValueEntryModel {
        ValueEntryModel(id: UUID(), name: name, type: type, value: value, diceId: diceId)
    }

    static func groupEntry(_ name: String, to group: ValueModel) -> ValueEntryModel {
        ValueEntryModel(id: UUID(), name: name, type: .text, value: "", valueId: group.id)
    }

    static func resolver(_ models: [ValueModel]) -> (UUID) -> ValueModel? {
        let byId = Dictionary(uniqueKeysWithValues: models.map { ($0.id, $0) })
        return { byId[$0] }
    }
}

// MARK: - Template

@MainActor
@Suite("Character import template")
struct CharacterTemplateBuilderTests {
    fileprivate typealias Fixture = PdfImportFixture

    @Test("A reference's own entries are the root section, its groups follow as sections with their parent")
    func structure() {
        let skills = ValueModel(id: UUID(), name: "Skills", entries: [Fixture.value("Climbing", "7", type: .number)])
        let basics = ValueModel(id: UUID(), name: "Basics", entries: [Fixture.value("Race", "Dwarf"), Fixture.groupEntry("Skills", to: skills)])
        let diceId = UUID()
        let reference = ValueModel(id: UUID(), name: "Brakka", entries: [
            Fixture.value("Strength", "14", type: .number, diceId: diceId),
            Fixture.value("Notes", "A long note about the character, longer than forty characters in total"),
            Fixture.groupEntry("Basics", to: basics),
        ])

        let build = CharacterTemplateBuilder.build(from: reference, resolve: Fixture.resolver([basics, skills]))

        let sections = build.template.sections
        #expect(sections.map(\.title) == ["", "Basics", "Skills"])
        #expect(sections[0].entries.map(\.name) == ["Strength", "Notes"])
        #expect(sections[0].entries[0].kind == .number)
        #expect(sections[0].entries[0].supportsDice)
        #expect(sections[0].entries[1].example.count <= CharacterTemplate.maximumExampleLength)
        #expect(!sections[1].entries[0].supportsDice)
        #expect(build.plan.rootSectionId == sections[0].id)
        #expect(build.plan.groups.map(\.title) == ["Basics", "Skills"])
        #expect(build.plan.groups[1].parentSectionId == build.plan.groups[0].sectionId)
        #expect(!build.wasCut)
    }

    @Test("A group that points back to the reference or to itself is read once")
    func cycles() {
        let loop = ValueModel(id: UUID(), name: "Loop", entries: [Fixture.value("Inner", "1")])
        loop.entries.append(Fixture.groupEntry("Loop", to: loop))
        let reference = ValueModel(id: UUID(), name: "Ref", entries: [Fixture.groupEntry("Loop", to: loop)])
        reference.entries.append(Fixture.groupEntry("Self", to: reference))

        let build = CharacterTemplateBuilder.build(from: reference, resolve: Fixture.resolver([loop, reference]))

        #expect(build.template.sections.map(\.title) == ["", "Loop"])
    }

    @Test("Hidden entries and nameless entries are not part of the template, markdown links are cut from examples")
    func hiddenAndExamples() {
        var hidden = Fixture.value("Secret", "1")
        hidden.displayState = DisplayStateMask.groupHidden.rawValue
        let reference = ValueModel(id: UUID(), name: "Ref", entries: [hidden, Fixture.value("  ", "x"), Fixture.value("Spells", "[Fireball](masterrpg://table/1)")])

        let build = CharacterTemplateBuilder.build(from: reference, resolve: { _ in nil })

        #expect(build.template.sections[0].entries.map(\.name) == ["Spells"])
        #expect(build.template.sections[0].entries[0].example == "Fireball")
    }

    @Test("A reference longer than the limit is cut and says so")
    func cut() {
        let entries = (1...(CharacterTemplateBuilder.maximumEntries + 10)).map { Fixture.value("Value \($0)", "1") }
        let build = CharacterTemplateBuilder.build(from: ValueModel(id: UUID(), name: "Big", entries: entries), resolve: { _ in nil })

        #expect(build.template.entryCount == CharacterTemplateBuilder.maximumEntries)
        #expect(build.wasCut)
    }
}

// MARK: - Model

@MainActor
@Suite("Character PDF import model")
struct CharacterPdfImportModelTests {
    final class Recorder {
        var saved = 0
        var sourceCalls = 0
        var savedName = ""
    }

    static let pair = CharacterSheetPair(label: "Strength", value: "14", page: 1)

    struct Failure: LocalizedError {
        var errorDescription: String? { "boom" }
    }

    static func steps(
        recorder: Recorder,
        pairs: [CharacterSheetPair] = [pair],
        sourceError: (any Error)? = nil,
        wait: Bool = false
    ) -> CharacterPdfImportSteps {
        CharacterPdfImportSteps(
            source: { _, _ in
                recorder.sourceCalls += 1
                if wait { try await Task.sleep(for: .seconds(30)) }
                if let sourceError { throw sourceError }
                return PdfSourceContent(name: "Sheet", pages: [], pairs: pairs, portraitImageData: nil)
            },
            read: { content, _ in await CharacterSheetImport.result(from: content.pairs) },
            save: { _, name, _ in
                recorder.saved += 1
                recorder.savedName = name
                return UUID()
            },
            name: { _ in "Brakka" }
        )
    }

    /// Waits until the model is no longer running.
    static func finish(_ model: CharacterPdfImportModel) async throws {
        try #require(await awaitCondition { !model.isRunning })
    }

    @Test("The PDF is chosen, its sheet closes, then the import starts")
    func choices() async throws {
        let recorder = Recorder()
        let model = CharacterPdfImportModel(steps: Self.steps(recorder: recorder))

        model.choosePdf(UUID())
        #expect(model.step == nil)
        model.sheetDidDismiss()
        #expect(!model.isRunning)

        model.begin()
        #expect(model.step == .pdf)
        model.choosePdf(UUID())
        // The same sheet asks for the optional reference Character next.
        #expect(model.step == .reference)
        #expect(!model.isRunning)
        model.chooseReference(nil)
        // The import waits until the sheet that closes has been dismissed.
        #expect(model.step == nil)
        #expect(!model.isRunning)
        model.sheetDidDismiss()
        #expect(model.isRunning)
        try await Self.finish(model)

        guard case .finished(_, let name) = model.phase else {
            Issue.record("expected finished, got \(model.phase)")
            return
        }
        #expect(name == "Brakka")
        #expect(recorder.saved == 1)
        #expect(recorder.savedName == "Sheet")
    }

    @Test("The chosen reference Character is handed to the read step")
    func referenceIsPassed() async throws {
        final class Box { var reference: UUID? }
        let box = Box()
        let reference = UUID()
        var steps = Self.steps(recorder: Recorder())
        steps.read = { content, referenceId in
            box.reference = referenceId
            return await CharacterSheetImport.result(from: content.pairs)
        }
        let model = CharacterPdfImportModel(steps: steps)
        model.begin()
        model.choosePdf(UUID())
        model.chooseReference(reference)
        model.sheetDidDismiss()
        try await Self.finish(model)
        #expect(box.reference == reference)
    }

    @Test("Cancelling the choice forgets the PDF")
    func cancelChoosing() {
        let model = CharacterPdfImportModel(steps: Self.steps(recorder: Recorder()))
        model.begin()
        model.choosePdf(UUID())
        model.chooseReference(UUID())
        model.cancelChoosing()
        model.sheetDidDismiss()
        #expect(model.step == nil)
        #expect(!model.isRunning)
    }

    @Test("A cancelled import saves nothing")
    func cancel() async throws {
        let recorder = Recorder()
        let model = CharacterPdfImportModel(steps: Self.steps(recorder: recorder, wait: true))
        model.start(pdfId: UUID())
        try #require(await awaitCondition { recorder.sourceCalls == 1 })

        model.cancel()

        #expect(model.phase == .idle)
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.phase == .idle)
        #expect(recorder.saved == 0)
    }

    @Test("Errors of a step and a sheet without pairs fail the import and save nothing", arguments: [
        (error: true, pairs: 1),
        (error: false, pairs: 0),
    ])
    func failures(error: Bool, pairs: Int) async throws {
        let recorder = Recorder()
        let model = CharacterPdfImportModel(steps: Self.steps(
            recorder: recorder,
            pairs: (0..<pairs).map { _ in Self.pair },
            sourceError: error ? Failure() : nil
        ))
        model.start(pdfId: UUID())
        try await Self.finish(model)

        guard case .failed(let message) = model.phase else {
            Issue.record("expected failed, got \(model.phase)")
            return
        }
        #expect(!message.isEmpty)
        #expect(recorder.saved == 0)
    }
}

// MARK: - Save

@MainActor
@Suite("Character PDF import save")
struct CharacterPdfImportSaveTests {
    @Test("The sheet is saved as a Character with the profile as its own entries and a hidden group for every other group")
    func saves() async throws {
        let root = try await MockRoot.importTestData()
        let result = await CharacterSheetImport.result(from: [
            CharacterSheetPair(label: "Strength", value: "14", page: 1),
            CharacterSheetPair(label: "Race", value: "Dwarf", page: 1),
            CharacterSheetPair(label: "Climbing", value: "RANG: I; EFFEKT: +2", page: 2, table: "Talent"),
            CharacterSheetPair(label: "Rope", value: "", page: 2, table: "Equipment"),
        ])

        let id = await root.editController.saveImportedCharacter(result: result, name: " Sheet ", portraitData: nil)

        let character = try #require(root.itemController.itemSync(for: id))
        #expect(character.name == "Sheet")
        #expect(character.photoId == nil)
        #expect(character.entries.map(\.name) == ["Race", "Attributes", "Talents", "Equipment"])
        #expect(character.entries[0].value == "Dwarf")

        let attributesId = try #require(character.entries[1].valueId)
        let attributes = try #require(root.itemController.itemSync(for: attributesId))
        #expect(attributes.entries.map(\.name) == ["Strength"])
        #expect(attributes.entries[0].type == .number)

        let groupId = try #require(character.entries[2].valueId)
        let group = try #require(root.itemController.itemSync(for: groupId))
        #expect(group.groupId == id)
        #expect(group.displayState & DisplayStateMask.groupHidden.rawValue != 0)
        #expect(group.entries.map(\.name) == ["Climbing"])
        #expect(group.entries.map(\.value) == ["RANG: I; EFFEKT: +2"])
    }

    @Test("The portrait becomes a photo item with a file, and the Character's photo")
    func savesPortrait() async throws {
        let root = try await MockRoot.importTestData()
        let result = await CharacterSheetImport.result(from: [CharacterSheetPair(label: "Race", value: "Dwarf", page: 1)])
        let context = try #require(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))

        let id = await root.editController.saveImportedCharacter(result: result, name: "Sheet", portraitData: output as Data)

        let character = try #require(root.itemController.itemSync(for: id))
        let photoId = try #require(character.photoId)
        #expect(character.photos == [photoId])
        let photo = try #require(root.photoRoot.itemControllable.itemSync(for: photoId))
        #expect(photo.name == "Sheet")
        #expect(photo.fileUrl != nil)
    }
}

#endif

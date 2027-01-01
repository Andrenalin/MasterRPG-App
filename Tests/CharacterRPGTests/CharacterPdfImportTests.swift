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
@testable import TableRPG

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

    @Test("A reference's own entries are the root section, its groups follow as sections")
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

    @Test("A number linked to other entries of the reference is a formula with the names of those entries")
    func formula() {
        let body = Fixture.value("Körper", "5", type: .number)
        let reference = ValueModel(id: UUID(), name: "Ref", entries: [body])
        let link = "[Körper](\(LinkBuilder.address(module: .value, itemId: reference.id, entryId: body.id)))"
        reference.entries.append(Fixture.value("Lebenskraft", "\(link)+10", type: .number))
        reference.entries.append(Fixture.value("Notiz", "\(link)", type: .text))
        reference.entries.append(Fixture.value("Fremd", "[X](\(LinkBuilder.address(module: .value, itemId: UUID(), entryId: UUID())))+1", type: .number))

        let entries = CharacterTemplateBuilder.build(from: reference, resolve: Fixture.resolver([reference])).template.sections[0].entries

        #expect(entries.map(\.formula) == [nil, CharacterTemplate.Formula(text: "{0}+10", referenceNames: ["Körper"]), nil, nil])
    }

    @Test("The tables a reference's entries link to are the tables of its group")
    func tableIds() {
        let tableId = UUID()
        let link = "[Flink](\(LinkBuilder.address(module: .table, itemId: tableId, entryId: UUID())))"
        let talents = ValueModel(id: UUID(), name: "Talente", entries: [Fixture.value(link, "RANG: I"), Fixture.value("Zäh", "2")])
        let reference = ValueModel(id: UUID(), name: "Ref", entries: [Fixture.value("Volk", "Elf"), Fixture.groupEntry("Talente", to: talents)])

        let build = CharacterTemplateBuilder.build(from: reference, resolve: Fixture.resolver([talents]))

        #expect(build.template.sections.map(\.tableIds) == [[], [tableId]])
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
                return PdfSourceContent(name: "Sheet", pairs: pairs, portraitImageData: nil)
            },
            read: { content, _, _ in await CharacterSheetImport.result(from: content.pairs) },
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
        steps.read = { content, referenceId, _ in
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

    @Test("A question about tables waits for the answer, and the answer reaches the read step")
    func tableQuestion() async throws {
        final class Box { var answer: UUID?? }
        let box = Box()
        let tableId = UUID()
        let choice = CharacterTableChoice(groupTitle: "Talente", entryNames: ["Flink"], candidates: [
            .init(id: tableId, name: "Talente", hints: [], matchCount: 1), .init(id: UUID(), name: "Talente", hints: [], matchCount: 1),
        ])
        var steps = Self.steps(recorder: Recorder())
        steps.read = { content, _, chooser in
            box.answer = .some(await chooser(choice))
            return await CharacterSheetImport.result(from: content.pairs)
        }
        let model = CharacterPdfImportModel(steps: steps)
        model.start(pdfId: UUID())

        try #require(await awaitCondition { model.tableChoice == choice })
        #expect(box.answer == nil)
        model.answerTable(tableId)
        try await Self.finish(model)

        #expect(box.answer == .some(tableId))
        #expect(model.tableChoice == nil)
    }

    @Test("Cancelling while a table question is open answers it with no table and saves nothing")
    func cancelTableQuestion() async throws {
        final class Box { var answer: UUID?? }
        let box = Box()
        let recorder = Recorder()
        var steps = Self.steps(recorder: recorder)
        steps.read = { content, _, chooser in
            box.answer = .some(await chooser(CharacterTableChoice(groupTitle: "Talente", entryNames: [], candidates: [])))
            return await CharacterSheetImport.result(from: content.pairs)
        }
        let model = CharacterPdfImportModel(steps: steps)
        model.start(pdfId: UUID())
        try #require(await awaitCondition { model.tableChoice != nil })

        model.cancel()

        try #require(await awaitCondition { box.answer != nil })
        #expect(box.answer == .some(nil))
        #expect(model.tableChoice == nil)
        #expect(model.phase == .idle)
        #expect(recorder.saved == 0)
    }

    @Test("Cancel while the Character is saved lets the save finish and ends with it, without a description")
    func cancelWhileSaving() async throws {
        final class Box {
            var continuation: CheckedContinuation<Void, Never>?
            var described = 0
        }
        let box = Box()
        let saved = UUID()
        var steps = Self.steps(recorder: Recorder())
        steps.save = { _, _, _ in
            await withCheckedContinuation { box.continuation = $0 }
            return saved
        }
        steps.describe = { _, _ in box.described += 1 }
        let model = CharacterPdfImportModel(steps: steps)
        model.start(pdfId: UUID())
        try #require(await awaitCondition { box.continuation != nil })

        model.cancel()

        #expect(model.isRunning)
        #expect(model.isFinishing)
        box.continuation?.resume()
        try await Self.finish(model)
        #expect(model.phase == .finished(characterId: saved, name: "Brakka"))
        #expect(box.described == 0)
    }

    @Test("A second filled sheet of the same file name with other values becomes its own Character")
    func secondSheetOfTheName() async throws {
        let root = try await MockRoot.importTestData()
        func result(_ values: [String]) -> CharacterImportResult {
            let entries = zip(["Stärke", "Geschick", "Verstand", "Leben"], values).map {
                CharacterImportResult.Entry(name: $0.0, kind: .number, value: $0.1, diceId: nil)
            }
            return CharacterImportResult(
                sections: [CharacterImportResult.Section(id: UUID(), title: "", entries: entries)], pendingDice: []
            )
        }
        func save(_ values: [String]) async -> CharacterImportSaved {
            await root.editController.importCharacter(
                result: result(values), name: "Charakterbogen", portraitData: nil, reuses: true, requiresMatchingValues: true
            )
        }
        let first = await save(["14", "12", "9", "20"])

        let other = await save(["8", "17", "15", "20"])
        let again = await save(["14", "12", "9", "20"])

        #expect(other.origin == .made)
        #expect(other.id != first.id)
        #expect(again.origin == .reused)
        #expect(again.id == first.id)
    }

    @Test("Closing the reference choice goes on without a reference Character, closing the PDF choice cancels")
    func closeChoosing() async throws {
        let recorder = Recorder()
        let model = CharacterPdfImportModel(steps: Self.steps(recorder: recorder))

        model.begin()
        model.closeChoosing()
        model.sheetDidDismiss()
        #expect(model.step == nil)
        #expect(!model.isRunning)

        model.begin()
        model.choosePdf(UUID())
        model.closeChoosing()
        #expect(model.step == nil)
        // The sheet's binding may report the close once more.
        model.closeChoosing()
        model.sheetDidDismiss()
        #expect(model.isRunning)
        try await Self.finish(model)
        #expect(recorder.saved == 1)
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

// MARK: - Table lookup

@MainActor
@Suite("Character import table lookup")
struct CharacterTableImportLookupTests {
    @Test("The entries named like a sheet's entries are found with the table's tags and folder names")
    func entryLinks() async throws {
        let root = try await MockRoot.importTestData()
        let folderId = UUID(), tableId = UUID(), entryId = UUID()
        let folder = TableModel(id: folderId, name: "Talente", category: .folder, entries: [], parentId: nil)
        let table = TableModel(
            id: tableId, name: "Liste", tags: ["Regeln"],
            entries: [TableEntryModel.fixture(id: entryId, name: "Flink"), TableEntryModel.fixture(name: "Zäh")],
            parentId: folderId
        )
        root.tableRoot.itemControllable.replaceImportedModel(model: folder, isInsert: true, forceSave: true)
        root.tableRoot.itemControllable.replaceImportedModel(model: table, isInsert: true, forceSave: true)

        let links = await CharacterTableImportLookup(tableRoot: root.tableRoot).entryLinks(named: ["FLINK", "Unbekannt"])

        let link = try #require(links.first { $0.tableId == tableId })
        #expect(links.filter { $0.tableId == tableId }.count == 1)
        #expect(link.entryName == "Flink")
        #expect(link.tableName == "Liste")
        #expect(link.hints.contains("Regeln") && link.hints.contains("Talente"))
        #expect(link.markdown.contains(tableId.uuidString) && link.markdown.contains(entryId.uuidString))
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

        let id = await root.editController.importCharacter(result: result, name: " Sheet ", portraitData: nil).id

        let character = try #require(root.itemController.itemSync(for: id))
        // CODE_AUDIT_32 §5.82: a sheet is a Character, not the legacy plain item.
        #expect(character.category == .character)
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

    @Test("A validated formula is saved as the entry's value with links to the entries it is calculated from")
    func savesFormula() async throws {
        let root = try await MockRoot.importTestData()
        let reference = ValueModel(id: UUID(), name: "Ref", entries: [
            ValueEntryModel(id: UUID(), name: "Körper", type: .number, value: "5"),
        ])
        let link = "[Körper](\(LinkBuilder.address(module: .value, itemId: reference.id, entryId: reference.entries[0].id)))"
        reference.entries.append(ValueEntryModel(id: UUID(), name: "Lebenskraft", type: .number, value: "\(link)+10"))
        let template = CharacterTemplateBuilder.build(from: reference, resolve: { $0 == reference.id ? reference : nil }).template
        let result = await CharacterSheetImport.result(
            from: [
                CharacterSheetPair(label: "Körper", value: "5", page: 1),
                CharacterSheetPair(label: "Lebenskraft", value: "15", page: 1),
                CharacterSheetPair(label: "Mut", value: "8", page: 1, table: "Attribute"),
            ],
            template: template
        )

        let id = await root.editController.importCharacter(result: result, name: "Sheet", portraitData: nil).id

        let character = try #require(root.itemController.itemSync(for: id))
        let body = try #require(character.entries.first { $0.name == "Körper" })
        let life = try #require(character.entries.first { $0.name == "Lebenskraft" })
        #expect(life.value == "[Körper](\(LinkBuilder.address(module: .value, itemId: id, entryId: body.id)))+10")
        #expect(life.type == .number)
        #expect(body.value == "5")
        #expect(root.linkController.calculate(entry: life) == "15")
    }

    @Test("A Character of the name gets the entries it lacks, into its groups, with their formulas pointing at its own")
    func mergesIntoExisting() async throws {
        let root = try await MockRoot.importTestData()
        func result(extra: Bool) -> CharacterImportResult {
            let body = CharacterImportResult.Entry(name: "Körper", kind: .number, value: "5", diceId: nil)
            var profile = [body]
            var talents = [CharacterImportResult.Entry(name: "Climbing", kind: .text, value: "I", diceId: nil)]
            if extra {
                profile.append(CharacterImportResult.Entry(
                    name: "Lebenskraft", kind: .number, value: "15", diceId: nil,
                    formula: CharacterImportResult.Formula(text: "{0}+10", references: [body.id])
                ))
                talents.append(CharacterImportResult.Entry(name: "Swimming", kind: .text, value: "II", diceId: nil))
            }
            return CharacterImportResult(sections: [
                CharacterImportResult.Section(id: UUID(), title: "", entries: profile),
                CharacterImportResult.Section(id: UUID(), title: "Talents", entries: talents),
            ], pendingDice: [])
        }
        let first = await root.editController.importCharacter(
            result: result(extra: false), name: "Rurik the Merged", portraitData: nil, reuses: true
        )
        let again = await root.editController.importCharacter(
            result: result(extra: false), name: "Rurik the Merged", portraitData: nil, reuses: true
        )
        #expect(again.id == first.id)
        #expect(again.origin == .reused)

        let merged = await root.editController.importCharacter(
            result: result(extra: true), name: "Rurik the Merged", portraitData: nil, reuses: true
        )

        #expect(merged.id == first.id)
        #expect(!merged.origin.additions.isEmpty)
        let character = try #require(root.itemController.itemSync(for: first.id))
        #expect(character.entries.map(\.name) == ["Körper", "Talents", "Lebenskraft"])
        let body = try #require(character.entries.first)
        let life = try #require(character.entries.last)
        #expect(life.value == "[Körper](\(LinkBuilder.address(module: .value, itemId: first.id, entryId: body.id)))+10")
        #expect(root.linkController.calculate(entry: life) == "15")
        let groupId = try #require(character.entries[1].valueId)
        #expect(root.itemController.itemSync(for: groupId)?.entries.map(\.name) == ["Climbing", "Swimming"])

        await root.itemController.removeImportAdditions(merged.origin.additions)

        #expect(root.itemController.itemSync(for: first.id)?.entries.map(\.name) == ["Körper", "Talents"])
        #expect(root.itemController.itemSync(for: groupId)?.entries.map(\.name) == ["Climbing"])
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

        let id = await root.editController.importCharacter(result: result, name: "Sheet", portraitData: output as Data).id

        let character = try #require(root.itemController.itemSync(for: id))
        let photoId = try #require(character.photoId)
        #expect(character.photos == [photoId])
        let photo = try #require(root.photoRoot.itemControllable.itemSync(for: photoId))
        #expect(photo.name == "Sheet")
        #expect(photo.fileUrl != nil)
    }
}

#endif

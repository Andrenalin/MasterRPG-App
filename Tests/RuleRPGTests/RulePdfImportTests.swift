// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import CoreRPG
import Foundation
import Testing

@testable import CharacterRPG
@testable import GeneratorRPG
@testable import PdfRPG
@testable import RuleRPG

private func germanText(_ sections: [AdventureTextSection]) -> AdventureText {
    let report = AdventureTextReport(
        pages: [], issues: [], language: "de", languageConfidence: 1, removedRunningLines: [], continuedParagraphs: 0, pictureTitleCount: 0
    )
    return AdventureText(sections: sections, report: report)
}

private func content(chapters: [RulePdfChapter], creatures: Int = 0) -> PdfRuleContent {
    let section = AdventureTextSection(title: "Regeln", content: "Text", firstPage: 1, lastPage: 1)
    let text = germanText([section])
    let table = PdfExtractedTable(name: "Völker", die: "W20", rows: [], page: 1)
    let monsters = (0..<creatures).map { number in
        AdventureCharacter(
            segmentIndex: number, name: "Wolf", sectionIndex: 0, page: 1,
            result: CharacterImportResult(sections: [], pendingDice: []), description: ""
        )
    }
    return PdfRuleContent(
        name: "Regelwerk", text: text, tables: PdfTableContent(name: "Regelwerk", tables: [table]), chapters: chapters,
        creatures: PdfCreatureContent(name: "Regelwerk", creatures: monsters, portraits: [:])
    )
}

private let creation = RulePdfChapter(kind: .creation, title: "Charaktererschaffung", paragraphs: [
    RulePdfParagraph(text: "Volk", isTitle: true, places: [RulePdfPlace(page: 1, bounds: .zero)]),
    RulePdfParagraph(text: "Wähle ein Volk.", places: [RulePdfPlace(page: 1, bounds: .zero)]),
])

/// What the fake steps of an import were told.
@MainActor
private final class Recorder {
    var saved: [RulePdfWrittenChapter]?
    var writers: [AdventureWriterModel] = []
    var addsMonsters: Bool?
    var listNames: [String]?
}

@MainActor
private func model(
    chapters: [RulePdfChapter], recorder: Recorder, writeError: RulePdfStepError? = nil, isPartlyPlain: Bool = false,
    available: [AdventureWriterModel] = [.onDevice, .privateCloud], read: (@MainActor () async throws -> Void)? = nil,
    listChoice: CharacterRuleListImportChoice? = nil, creatures: Int = 0, blueprintId: UUID? = nil
) -> RulePdfImportModel {
    RulePdfImportModel(steps: RulePdfImportSteps(
        read: { _, _, _ in
            try await read?()
            return content(chapters: chapters, creatures: creatures)
        },
        write: { _, _, _, writer in
            recorder.writers.append(writer)
            if let writeError { throw writeError }
            let step = RulePdfStep(title: "Volk", text: "Wähle ein Volk.", paragraphs: [1], tables: [0])
            return RulePdfDraft(steps: [step], isPartlyPlain: isPartlyPlain)
        },
        availableModels: { available },
        listChoice: { _ in listChoice },
        save: { content, written, lists, _ in
            recorder.listNames = lists.map { choice in choice.selection.sorted().map { choice.candidates[$0].name } }
            recorder.saved = written
            let item = RuleReviewItem(kind: .rule, itemId: UUID(), name: "Charaktererschaffung", page: 1)
            return RulePdfSavedRules(result: RulePdfImportResult(items: [item]), blueprintId: blueprintId)
        },
        finish: { saved, _, addsMonsters, _ in
            recorder.addsMonsters = addsMonsters
            return saved.result
        },
        completionPause: .zero
    ))
}

@Suite("Rule PDF import")
@MainActor
struct RulePdfImportTests {
    @Test("The steps of the model are saved, and a missing chapter is told")
    func run() async {
        let recorder = Recorder()
        let model = model(chapters: [creation], recorder: recorder)
        model.begin()
        model.choosePdf(UUID())
        #expect(await awaitCondition { !model.isDetectingLanguage })
        model.start()
        #expect(await awaitCondition { model.phase != .running })
        #expect(recorder.saved?.first?.plainReason == nil)
        #expect(recorder.saved?.first?.steps.map(\.title) == ["Volk"])
        #expect(model.notes == [.missingChapter(.levelUp)])
    }

    @Test("A chapter the model cannot write is saved as it is written", arguments: [
        (RulePdfStepError.unavailable, RulePdfPlainReason.unavailable),
        (.quotaReached, .quotaReached),
        (.nothingUsable, .failed),
    ])
    func plainText(error: RulePdfStepError, reason: RulePdfPlainReason) async {
        let recorder = Recorder()
        let model = model(chapters: [creation], recorder: recorder, writeError: error)
        model.start(pdfId: UUID())
        #expect(await awaitCondition { model.phase != .running })
        #expect(recorder.saved?.first?.plainReason == reason)
        #expect(recorder.saved?.first?.steps.map(\.text) == ["Wähle ein Volk."])
        #expect(model.notes.contains(.plainText(reason)))
    }

    @Test("The best model is offered first, and the on-device one writes when the user picks it")
    func pickedModel() async {
        let recorder = Recorder()
        let model = model(chapters: [creation], recorder: recorder)
        model.begin()
        model.choosePdf(UUID())
        #expect(await awaitCondition { !model.isDetectingLanguage })
        #expect(model.stepModel == .privateCloud)
        model.stepModel = .onDevice
        model.start()
        #expect(await awaitCondition { model.phase != .running })
        #expect(recorder.writers == [.onDevice])
    }

    @Test("Without Private Cloud Compute the on-device model writes, and a part it left out is told")
    func onlyOnDevice() async {
        let recorder = Recorder()
        let model = model(chapters: [creation], recorder: recorder, isPartlyPlain: true, available: [.onDevice])
        model.start(pdfId: UUID())
        #expect(await awaitCondition { model.phase != .running })
        #expect(recorder.writers == [.onDevice])
        #expect(model.notes.contains(.plainText(.failed)))
    }

    @Test("The import waits for the blueprint, then adds the monsters", arguments: [true, false])
    func editBlueprint(addsMonsters: Bool) async {
        let recorder = Recorder()
        let blueprintId = UUID()
        let model = model(chapters: [creation], recorder: recorder, creatures: 1, blueprintId: blueprintId)
        model.start(pdfId: UUID())

        #expect(await awaitCondition { model.phase == .editingBlueprint })
        #expect(model.blueprintId == blueprintId)
        // The Rules are saved, the monsters are not.
        #expect(recorder.saved != nil && recorder.addsMonsters == nil)
        if addsMonsters { model.addMonsters() } else { model.skipMonsters() }

        #expect(await awaitCondition { model.phase == .reviewing })
        #expect(recorder.addsMonsters == addsMonsters)
    }

    @Test("Cancel while the blueprint is changed keeps what was saved, without monsters")
    func cancelAtTheBlueprint() async {
        let recorder = Recorder()
        let model = model(chapters: [creation], recorder: recorder, creatures: 1, blueprintId: UUID())
        model.start(pdfId: UUID())
        #expect(await awaitCondition { model.phase == .editingBlueprint })

        model.cancel()

        #expect(model.phase == .reviewing)
        #expect(recorder.addsMonsters == nil)
    }

    @Test("Without a blueprint the monsters are added without a pause")
    func noBlueprint() async {
        let recorder = Recorder()
        let model = model(chapters: [creation], recorder: recorder, creatures: 1)
        model.start(pdfId: UUID())

        #expect(await awaitCondition { model.phase == .reviewing })
        #expect(recorder.addsMonsters == true)
    }

    private func listChoice() -> CharacterRuleListImportChoice {
        let rows = (1...8).map { (name: "Talent \($0)", content: "KRI \($0) (III)") }
        return CharacterRuleListImportChoice(
            candidates: [CharacterRuleListCandidate(name: "Talente", rows: rows, page: 1, isDice: false)],
            texts: ["Wähle ein Talent. Jedes Talent kostet einen Punkt."], computed: []
        )
    }

    @Test("The import waits for the Tables of the list Rules, and saves with them")
    func chooseLists() async {
        let recorder = Recorder()
        let model = model(chapters: [creation], recorder: recorder, listChoice: listChoice())
        model.start(pdfId: UUID())

        #expect(await awaitCondition { model.phase == .choosingLists })
        #expect(model.listChoice?.selection == [0])
        // Nothing is written or saved while the choice is up.
        #expect(recorder.writers.isEmpty && recorder.saved == nil)
        model.continueImport()

        #expect(await awaitCondition { model.phase == .reviewing })
        #expect(recorder.listNames == ["Talente"])
    }

    @Test("Cancel while the Tables are chosen saves nothing, and the next import starts")
    func cancelAtTheChoice() async {
        let recorder = Recorder()
        let model = model(chapters: [creation], recorder: recorder, listChoice: listChoice())
        model.start(pdfId: UUID())
        #expect(await awaitCondition { model.phase == .choosingLists })

        model.cancel()

        #expect(model.phase == .idle)
        #expect(model.listChoice == nil)
        model.start(pdfId: UUID())
        #expect(await awaitCondition { model.phase == .choosingLists })
        #expect(recorder.saved == nil)
    }

    @Test("Cancel while the PDF is read saves nothing")
    func cancel() async {
        let recorder = Recorder()
        let model = model(chapters: [creation], recorder: recorder, read: { try await Task.sleep(for: .seconds(600)) })
        model.start(pdfId: UUID())
        model.cancel()
        #expect(model.phase == .idle)
        #expect(recorder.saved == nil)
    }

    @Test("A link leaves a line of links with its separator, and a line without links goes")
    func links() {
        let a = "[A](x://a)"
        let b = "[B](x://b)"
        #expect(RulePdfLinks.replacing(a, with: nil, in: "Do it.\n\nTables: \(a) · \(b)") == "Do it.\n\nTables: \(b)")
        #expect(RulePdfLinks.replacing(b, with: nil, in: "Do it.\n\nTables: \(a) · \(b)") == "Do it.\n\nTables: \(a)")
        #expect(RulePdfLinks.replacing(a, with: nil, in: "Do it.\n\nTables: \(a)") == "Do it.")
        #expect(RulePdfLinks.replacing(a, with: "[C](x://a)", in: "Tables: \(a)") == "Tables: [C](x://a)")
    }

    @Test("A table is marked where its title and entries stand")
    func tableAreas() {
        var section = AdventureTextSection(title: "", content: "", firstPage: 4, lastPage: 4)
        section.regions = [
            AdventureTextRegion(page: 4, bounds: CGRect(x: 0, y: 30, width: 10, height: 10), text: "Völker", isTitle: true),
            AdventureTextRegion(page: 4, bounds: CGRect(x: 0, y: 20, width: 10, height: 10), text: "1-8 Ein Mensch aus der Stadt", isTitle: false),
            AdventureTextRegion(page: 4, bounds: CGRect(x: 0, y: 10, width: 10, height: 10), text: "Etwas anderes", isTitle: false),
            AdventureTextRegion(page: 9, bounds: CGRect(x: 0, y: 0, width: 10, height: 10), text: "Ein Mensch aus der Stadt", isTitle: false),
        ]
        let text = germanText([section])
        let areas = RulePdfAreas.areas(ofTableOnPage: 4, title: "Völker", probes: ["Ein Mensch aus der Stadt", "Ja"], in: text)
        #expect(areas.map(\.rect.minY) == [30, 20])
    }
}
#endif

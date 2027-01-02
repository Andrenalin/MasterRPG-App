// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)
import CoreGraphics
import Foundation
import FoundationModels
import Testing

@testable import GeneratorRPG

/// A text of headings and paragraphs, a section for each heading.
private func text(_ blocks: [(page: Int, title: Bool, text: String)], titleHeight: CGFloat = 20) -> AdventureText {
    var sections: [AdventureTextSection] = []
    for (index, block) in blocks.enumerated() {
        let region = AdventureTextRegion(
            page: block.page, bounds: CGRect(x: 0, y: CGFloat(800 - index * 30), width: 200, height: block.title ? titleHeight : 10),
            text: block.text, isTitle: block.title
        )
        if block.title || sections.isEmpty {
            sections.append(AdventureTextSection(
                title: block.title ? block.text : "", content: "", firstPage: block.page, lastPage: block.page, regions: [region]
            ))
        } else {
            sections[sections.count - 1].regions.append(region)
        }
    }
    let report = AdventureTextReport(
        pages: [], issues: [], language: "de", languageConfidence: 1, removedRunningLines: [], continuedParagraphs: 0, pictureTitleCount: 0
    )
    return AdventureText(sections: sections, report: report)
}

@Suite("Rule PDF chapters")
struct RulePdfChapterFinderTests {
    private let book = text([
        (11, true, "Charaktere"), (11, false, "Über Charaktere."),
        (13, true, "Charaktererschaffung"), (13, false, "Wähle ein Volk."),
        (14, true, "Attribute verteilen"), (14, false, "Verteile 20 Punkte."),
        (18, true, "Erfahrung"), (18, false, "Für 1000 EP steigt man auf."),
        (20, true, "Heldenklassen"), (20, false, "Ab Stufe 10."),
    ])

    private let outline = [
        RulePdfOutlineEntry(title: "Charaktere", page: 11, level: 0),
        RulePdfOutlineEntry(title: "Charaktererschaffung", page: 13, level: 1),
        RulePdfOutlineEntry(title: "Erfahrung", page: 18, level: 1),
        RulePdfOutlineEntry(title: "Heldenklassen", page: 20, level: 1),
        RulePdfOutlineEntry(title: "EP-Vergabe", page: 98, level: 1),
    ]

    @Test("The outline tells where a chapter starts and ends")
    func byOutline() {
        let chapters = RulePdfChapterFinder.chapters(outline: outline, text: book)
        #expect(chapters.map(\.kind) == [.creation, .levelUp])
        #expect(chapters.first?.paragraphs.map(\.text) == [
            "Charaktererschaffung", "Wähle ein Volk.", "Attribute verteilen", "Verteile 20 Punkte.",
        ])
        #expect(chapters.last?.paragraphs.map(\.text) == ["Erfahrung", "Für 1000 EP steigt man auf."])
        #expect(chapters.first?.firstPage == 13)
        #expect(chapters.last?.lastPage == 18)
    }

    @Test("Without an outline the next heading of the same size ends the chapter")
    func byHeadings() {
        let small = text([
            (1, false, "Inhalt"),
            (3, true, "Character Creation"), (3, false, "Pick a race."),
            (4, true, "Combat"), (4, false, "Roll to hit."),
        ])
        let chapters = RulePdfChapterFinder.chapters(outline: [], text: small)
        #expect(chapters.map(\.kind) == [.creation])
        #expect(chapters.first?.paragraphs.map(\.text) == ["Character Creation", "Pick a race."])
    }

    @Test("A chapter whose title heads its pages lasts as long as that head, past headings as large as the title")
    func runningHead() {
        let small = text([
            (13, true, "Character Creation"), (13, true, "1. Choosing Race"), (13, false, "Pick a race."),
            (14, true, "Character Creation"), (14, true, "2. Choosing Class"), (14, false, "Pick a class."),
            (15, true, "Combat"), (15, false, "Roll to hit."),
        ])
        let chapter = RulePdfChapterFinder.chapters(outline: [], text: small).first
        #expect(chapter?.lastPage == 14)
        #expect(chapter?.paragraphs.map(\.text).contains("Pick a class.") == true)
    }

    @Test("A heading with nothing under it, as in the contents, is not the chapter")
    func contentsLine() {
        let small = text([
            (1, true, "Level Up"),
            (30, true, "Level Up"), (30, false, "Gain 8 hit points."),
        ])
        let chapters = RulePdfChapterFinder.chapters(outline: [], text: small)
        #expect(chapters.first?.firstPage == 30)
    }

    @Test("A part a break cut off is a further place of its paragraph")
    func continuation() {
        var cut = text([(2, true, "Erfahrung"), (2, false, "Ein Satz, der weitergeht.")])
        cut.sections[0].regions.append(AdventureTextRegion(
            page: 3, bounds: CGRect(x: 0, y: 700, width: 200, height: 10), text: "weitergeht.", isTitle: false, isContinuation: true
        ))
        let paragraphs = RulePdfChapterFinder.paragraphs(of: cut)
        #expect(paragraphs.count == 2)
        #expect(paragraphs.last?.places.map(\.page) == [2, 3])
    }

    @Test("A very long chapter is cut")
    func longChapter() {
        let long = text([(1, true, "Erfahrung")] + Array(repeating: (1, false, String(repeating: "a", count: 10_000)), count: 8))
        let chapter = RulePdfChapterFinder.chapters(outline: [], text: long).first
        #expect(chapter?.isCut == true)
        #expect(chapter?.paragraphs.count == 5)
    }

    @Test(
        "Headings that name a chapter",
        arguments: [
            ("Charaktererschaffung", RulePdfChapterKind.creation), ("3. Creating a Character", .creation),
            ("Die Charaktererstellung im Detail", .creation), ("Erfahrung", .levelUp), ("Erfahrung und Stufen", .levelUp),
            ("Level-Up", .levelUp), ("Chapter 4: Advancement", .levelUp),
        ]
    )
    func names(title: String, kind: RulePdfChapterKind) {
        #expect(RulePdfChapterFinder.rank(of: title, for: kind) != nil)
    }

    @Test("Headings that only sound like a chapter", arguments: ["Erfahrene Gegner", "EP-Vergabe", "Experienced Foes", "Charaktere"])
    func otherHeadings(title: String) {
        #expect(RulePdfChapterKind.allCases.allSatisfy { RulePdfChapterFinder.rank(of: title, for: $0) == nil })
    }
}

@Suite("Rule PDF steps")
struct RulePdfStepWriterTests {
    private let chapter = RulePdfChapter(kind: .creation, title: "Erschaffung", paragraphs: [
        RulePdfParagraph(text: "Volk", isTitle: true, places: [RulePdfPlace(page: 13, bounds: .zero)]),
        RulePdfParagraph(text: "Würfle auf der Tabelle Völker.", places: [RulePdfPlace(page: 13, bounds: .zero)]),
        RulePdfParagraph(text: "Attribute", isTitle: true, places: [RulePdfPlace(page: 14, bounds: .zero)]),
        RulePdfParagraph(text: "Verteile 20 Punkte.", places: [RulePdfPlace(page: 14, bounds: .zero)]),
    ])

    private let tables = [RulePdfTableName(name: "Sprüche", page: 58), RulePdfTableName(name: "Völker", page: 13)]

    @Test("Without a model each heading is a step with its text and the tables it names")
    func plainSteps() {
        let steps = RulePdfStepWriter.plainSteps(chapter, tables: tables)
        #expect(steps.map(\.title) == ["Volk", "Attribute"])
        #expect(steps.map(\.paragraphs) == [[0, 1], [2, 3]])
        #expect(steps.map(\.tables) == [[1], []])
        #expect(steps.first?.text == "Würfle auf der Tabelle Völker.")
    }

    @Test("Numbers of the answer that stand for nothing are dropped")
    func cleanedAnswer() {
        let answer = GeneratedRuleSteps(steps: [
            GeneratedRuleStep(title: " Volk ", instruction: "Wähle ein Volk.", paragraphs: [1, 1, 9], tables: [1, -1, 2]),
            GeneratedRuleStep(title: "", instruction: " ", paragraphs: [], tables: []),
        ])
        let steps = RulePdfStepWriter.steps(from: answer, paragraphs: [0, 1, 2, 3], tables: [1])
        #expect(steps == [RulePdfStep(title: "Volk", text: "Wähle ein Volk.", paragraphs: [1], tables: [1])])
    }

    @Test("A request lists the tables on the pages of the chapter and those its text names")
    func tablesOfRequest() {
        let book = tables + [
            RulePdfTableName(name: "Punkte", page: 90),
            RulePdfTableName(name: "Völker", page: 120),
            RulePdfTableName(name: "Beute", page: 158),
        ]
        #expect(RulePdfStepWriter.listedTables(book, in: chapter) == [1, 2])
        let prompt = RulePdfStepWriter.prompt(chapter, tables: book)
        #expect(prompt.contains("[3] Verteile 20 Punkte."))
        #expect(prompt.contains("1: Völker, page 13"))
        #expect(!prompt.contains("Beute"))
    }

    @Test("Paragraph numbers the small model wrote into a step are its source, other brackets stay")
    func writtenNumbers() {
        let numbers: Set<Int> = [3, 113, 120]
        #expect(RulePdfStepWriter.withoutNumbers("Kostet 1 TP. (113)", of: numbers) == ("Kostet 1 TP.", [113]))
        #expect(RulePdfStepWriter.withoutNumbers("Notiere EP [3, 120].", of: numbers) == ("Notiere EP.", [3, 120]))
        #expect(RulePdfStepWriter.withoutNumbers("Siehe Tabelle (9)", of: numbers) == ("Siehe Tabelle (9)", []))
        #expect(RulePdfStepWriter.withoutNumbers("Abwehr (+1)", of: numbers) == ("Abwehr (+1)", []))
    }

    /// A chapter of two headings, each with a text too long to go together into one request of the small model.
    private var longChapter: RulePdfChapter {
        let long = String(repeating: "Wort ", count: 400)
        var chapter = chapter
        chapter.paragraphs[1].text = long
        chapter.paragraphs[3].text = long
        return chapter
    }

    @Test("A chapter goes to the small model in pieces of one heading each")
    func pieces() {
        #expect(RulePdfStepWriter.pieces(of: chapter.paragraphs, length: 3_000) == [[0, 1], [2, 3]])
        #expect(RulePdfStepWriter.pieces(of: longChapter.paragraphs, length: 3_000) == [[0, 1], [2, 3]])
        #expect(RulePdfStepWriter.pieces(of: chapter.paragraphs, length: 1) == [[0], [1], [2], [3]])
    }

    @Test("Each piece keeps the numbers of its paragraphs, and one the model fails on stays as it is written")
    func pieceFails() async throws {
        struct Refused: Error {}
        let draft = try await RulePdfStepWriter.draftInPieces(longChapter, tables: tables) { prompt in
            guard !prompt.contains("[2] Attribute") else { throw Refused() }
            #expect(prompt.contains("[0] Volk"))
            return GeneratedRuleSteps(steps: [GeneratedRuleStep(title: "Volk", instruction: "Wähle.", paragraphs: [1, 3], tables: [])])
        }
        #expect(draft.isPartlyPlain)
        #expect(draft.steps.map(\.title) == ["Volk", "Attribute"])
        #expect(draft.steps.map(\.paragraphs) == [[0, 1], [2, 3]])
    }

    @Test("A piece that is too long for the model is halved")
    func pieceTooLong() async throws {
        let draft = try await RulePdfStepWriter.draftInPieces(chapter, tables: tables) { prompt in
            if prompt.contains("[0] Volk"), prompt.contains("[1] ") {
                throw LanguageModelError.contextSizeExceeded(.init(contextSize: 4096, tokenCount: 5000, debugDescription: "too long"))
            }
            let first = prompt.contains("[0] Volk") ? 0 : prompt.contains("[2] Attribute") ? 2 : 1
            return GeneratedRuleSteps(steps: [GeneratedRuleStep(title: "\(first)", instruction: "Text.", paragraphs: [first], tables: [])])
        }
        #expect(!draft.isPartlyPlain)
        #expect(draft.steps.map(\.title) == ["0", "1", "2"])
    }

    @Test("A model that answers no piece writes nothing")
    func nothingAnswered() async {
        struct Refused: Error {}
        await #expect(throws: RulePdfStepError.nothingUsable) {
            _ = try await RulePdfStepWriter.draftInPieces(chapter, tables: tables) { _ in throw Refused() }
        }
    }

    @Test("A table is named only by its whole name")
    func wholeNames() {
        #expect(RulePdfStepWriter.isNamed("Volk", in: "Wähle dein Volk."))
        #expect(!RulePdfStepWriter.isNamed("Volk", in: "Die Volksfähigkeiten."))
        #expect(!RulePdfStepWriter.isNamed("LP", in: "Du bekommst 2 LP."))
    }
}
#endif

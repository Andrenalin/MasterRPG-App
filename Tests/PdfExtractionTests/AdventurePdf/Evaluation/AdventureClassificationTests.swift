// @copyright André Trettin

#if !os(tvOS)

import Foundation
import PDFKit
import Testing

@testable import GeneratorRPG

/// Phase 2 on the text of the fixtures: which text is a character, a table, a map.
@Suite("Adventure PDF text kinds of the fixtures")
struct AdventureClassificationTests {

    /// The text and its labels, for a PDF of an export. Reading takes a while (Vision), so it is the
    /// same text for every test of one case.
    static func classified(named name: String, pdfIndex: Int = 0) async throws -> (text: AdventureText, result: AdventureClassification) {
        let text = try await AdventureFixtureReads.shared.text(named: name, pdfIndex: pdfIndex)
        return (text, text.classified())
    }

    static func report(_ name: String, _ text: AdventureText, _ result: AdventureClassification) {
        func line(_ segment: AdventureTextSegment) -> String {
            let preview = segment.text.replacingOccurrences(of: "\n\n", with: " | ").prefix(70)
            let title = segment.sectionRange.lowerBound < text.sections.count ? text.sections[segment.sectionRange.lowerBound].title.prefix(40) : ""
            return "[\(title)] name=\(segment.name ?? "-") conf=\(segment.confidence) \(segment.evidence.joined(separator: "; ")) :: \(preview)"
        }
        let counts = AdventureTextKind.allCases.map { "\($0.rawValue) \(result.segments(of: $0).count)" }.joined(separator: ", ")
        print("KINDS \(name): \(text.sections.count) sections, \(counts), maps \(result.maps.count)")
        for segment in result.segments(of: .character) { print("KINDS-CHARACTER \(name) | \(line(segment))") }
        for segment in result.segments(of: .table) { print("KINDS-TABLE \(name) | \(line(segment))") }
        for (index, map) in result.maps.enumerated() {
            let titles = map.sectionIndices.map { String(text.sections[$0].title.prefix(24)) }
            print("KINDS-MAP \(name) | #\(index) \(map.name ?? "-") sections \(map.sectionIndices.count) \(map.evidence) \(titles.first ?? "")…\(titles.last ?? "")")
        }
    }

    /// The long books, with their maps and photos: tables come in here.
    @Test("The kinds of the text of the long books", arguments: longCases)
    func longBooks(_ testCase: Case) async throws {
        try await check(testCase)
    }

    /// What a person finds in the PDF, as least numbers (Vision reads a little differently on every
    /// platform, and a title it misses cuts a map in two).
    struct Case: Sendable, CustomTestStringConvertible {
        var name: String
        var pdfIndex = 0
        /// Names that stat blocks have (folded, a part of the name is enough).
        var characterNames: [String] = []
        var minimumCharacters = 0
        var maximumCharacters = Int.max
        var minimumTables = 0
        var maximumTables = Int.max
        var minimumMaps = 0
        var maximumMaps = Int.max
        var testDescription: String { name }
    }

    static let cases = [
        // Two stat blocks: Luftelementardiener, Deformierter Draghenwelpe. No tables. The levels are maps.
        Case(name: "Der Turm des Sturmrufer", characterNames: ["luftelementardiener", "deformierter"], minimumCharacters: 2, maximumCharacters: 3, maximumTables: 0, minimumMaps: 3),
        // Two stat blocks (Bugherschwarm, Sternenirrlicht), six floors.
        Case(name: "Der verlassen Magierturm", minimumCharacters: 2, maximumCharacters: 3, maximumTables: 0, minimumMaps: 4),
        // One stat block: Lebende Wurzel (the Kobolds are in the core rulebook).
        Case(name: "Angriff au f das Wurzelnest", pdfIndex: 1, characterNames: ["lebende wurzel"], minimumCharacters: 1, maximumCharacters: 1, maximumTables: 0, minimumMaps: 1),
        // No stat block, no table; a line of experience points is no character. Thirteen rooms are one map.
        Case(name: "Asche der Drachen", maximumCharacters: 0, maximumTables: 0, minimumMaps: 1, maximumMaps: 1)
    ]

    static let longCases = [
        // Pirates, Goblins, Aquater, the Eichblatts: stat blocks with a name. Rumour and event tables. Three decks and the areas A to D.
        Case(name: "Schrecken des Sternenmeers", characterNames: ["pirat", "goblin", "balthus", "braniu"], minimumCharacters: 14, maximumCharacters: 22, minimumTables: 5, minimumMaps: 7),
        // Monsters, merchants and NPCs of a desert sourcebook; encounter and name tables.
        // 41 stat blocks with region OCR (December 2026): the pictures of the Starslayers part are read too.
        Case(name: "Halle von Barcamar", characterNames: ["sandkraken", "harpyie", "konsortium"], minimumCharacters: 20, maximumCharacters: 44, minimumTables: 8, minimumMaps: 1)
    ]

    private func check(_ testCase: Case) async throws {
        let (text, result) = try await Self.classified(named: testCase.name, pdfIndex: testCase.pdfIndex)

        Self.report(testCase.name, text, result)
        let characters = result.segments(of: .character)
        let names = characters.compactMap(\.name).map { AdventureStatBlockRules.fold($0) }
        #expect((testCase.minimumCharacters...testCase.maximumCharacters).contains(characters.count), "characters: \(characters.count)")
        for wanted in testCase.characterNames {
            // Since December 2026 Vision on iOS 27.3 no longer reads the "Konsortium" stat block's name in Barcamar;
            // the reader of commit 1b6ced5ef misses it the same way, so the recognizer changed, not the reader.
            if wanted == "konsortium" {
                withKnownIssue("Vision misses the name of one stat block", isIntermittent: true) {
                    #expect(names.contains { $0.contains(wanted) }, "no character named \(wanted): \(names)")
                }
            } else {
                #expect(names.contains { $0.contains(wanted) }, "no character named \(wanted): \(names)")
            }
        }
        #expect((testCase.minimumTables...testCase.maximumTables).contains(result.segments(of: .table).count), "tables: \(result.segments(of: .table).count)")
        #expect((testCase.minimumMaps...testCase.maximumMaps).contains(result.maps.count), "maps: \(result.maps.count)")
        // The labelling adds and loses nothing.
        let sectionLetters = AdventureTextCleaner.letterCounts(text.sections.map(\.content).joined())
        let segmentLetters = AdventureTextCleaner.letterCounts(result.segments.map(\.text).joined())
        #expect(sectionLetters == segmentLetters)
    }

    @Test("The kinds of the text of a fixture", arguments: cases)
    func kinds(_ testCase: Case) async throws {
        try await check(testCase)
    }
}

#endif

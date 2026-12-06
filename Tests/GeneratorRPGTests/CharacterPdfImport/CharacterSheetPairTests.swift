// @copyright André Trettin

#if !os(tvOS)

import Foundation
import Testing

@testable import GeneratorRPG

/// The extraction's code parts: the model's lines, the check against the sheet, the rows and the
/// windows. The model's own answers are measured by the extraction evaluation.
@Suite("Character sheet pairs")
struct CharacterSheetPairTests {
    typealias Line = CharacterSheetPairLine

    static let sheet = """
    SPIELER:   CHARAKTER:
    Kristian   Brogolosch
    VOLK:   Zwerg   STUFE   8
    ERFAHRUNGSPUNKTE   3.269
    LEBENSKRAFT   KÖR+HÄ+10
    Laufen   3,5   Menschen
    Waffe: Hammer 1W6+2
    GEBURTSTAG:   13.4.1841
    """

    static func verify(_ lines: [Line], seen: Set<String> = []) -> (pairs: [CharacterSheetPair], rejected: [CharacterSheetPairVerifier.Rejected]) {
        CharacterSheetPairVerifier.verified(lines, pageText: sheet, page: 1, seenLabels: seen)
    }

    // MARK: Format

    @Test("Lines are label | value; bullets, numbering, outer pipes and quotes are removed")
    func parsesLines() {
        let answer = """
        Volk | Zwerg
        - Stufe | 8
        1. "Klasse" | **Heiler**
        | Name | Brogolosch |
        |---|---|
        no separator here
        Waffe | Hammer | 1W6+2
        Leer |
        | Wert
        """
        let lines = CharacterSheetPairFormat.lines(from: answer, limit: 20)
        #expect(lines == [
            Line(label: "Volk", value: "Zwerg"),
            Line(label: "Stufe", value: "8"),
            Line(label: "Klasse", value: "Heiler"),
            Line(label: "Name", value: "Brogolosch"),
            Line(label: "Waffe", value: "Hammer | 1W6+2"),
        ])
    }

    @Test("The number of lines is limited")
    func limit() {
        let answer = (1...10).map { "A\($0) | \($0)" }.joined(separator: "\n")
        #expect(CharacterSheetPairFormat.lines(from: answer, limit: 3).count == 3)
    }

    // MARK: Check

    @Test("A label and value that stand on the sheet are kept as written, a colon after the label is dropped")
    func keepsSheetValues() {
        let result = Self.verify([Line(label: "Volk:", value: "Zwerg"), Line(label: "Stufe", value: "8")])
        #expect(result.pairs.map(\.label) == ["Volk", "Stufe"])
        #expect(result.pairs.map(\.value) == ["Zwerg", "8"])
        #expect(result.rejected.isEmpty)
    }

    @Test("A value or a label that is not on the sheet is rejected")
    func rejectsInvention() {
        let result = Self.verify([
            Line(label: "Volk", value: "Elf"),
            Line(label: "Gespielt von", value: "Ernst"),
        ])
        #expect(result.pairs.isEmpty)
        #expect(result.rejected.map(\.reason) == [.valueNotOnSheet, .labelNotOnSheet])
    }

    @Test("A number is only found as a whole number, a word only as a whole word")
    func wholeWords() {
        #expect(Self.verify([Line(label: "Stufe", value: "1")]).pairs.isEmpty)
        #expect(Self.verify([Line(label: "Erfahrungspunkte", value: "3.2")]).pairs.isEmpty)
        #expect(Self.verify([Line(label: "Erfahrungspunkte", value: "269")]).pairs.isEmpty)
        #expect(Self.verify([Line(label: "Erfahrungspunkte", value: "3.269")]).pairs.count == 1)
        #expect(Self.verify([Line(label: "Volk", value: "Mensch")]).pairs.isEmpty)
        #expect(Self.verify([Line(label: "Laufen", value: "3.5")]).pairs.count == 1)
        #expect(Self.verify([Line(label: "Laufen", value: "3,5")]).pairs.count == 1)
    }

    @Test("A printed formula is a caption, not a value")
    func formulaCaptions() {
        for caption in ["KÖR+HÄ+10", "KÖR+HÄ+PA", "(AGI/2)+1", "GEI+GE-PA", "BOD+C0+AV"] {
            #expect(CharacterSheetPairVerifier.looksLikeFormulaCaption(caption), "\(caption)")
        }
        for value in ["Initiative +2, GA-1", "GA-1", "1W6+2", "Zwerg", "13.4.1841", "-1 /2m, Nahkampf", "+1"] {
            #expect(!CharacterSheetPairVerifier.looksLikeFormulaCaption(value), "\(value)")
        }
        let result = Self.verify([Line(label: "Lebenskraft", value: "KÖR+HÄ+10")])
        #expect(result.rejected.map(\.reason) == [.formulaCaption])
    }

    @Test("A value that is another label of the answer or ends with a colon is rejected")
    func valueIsLabel() {
        let result = Self.verify([
            Line(label: "Spieler", value: "Charakter"),
            Line(label: "Charakter", value: "Brogolosch"),
            Line(label: "Volk", value: "Waffe:"),
        ])
        #expect(result.pairs.map(\.label) == ["Charakter"])
        #expect(result.rejected.map(\.reason) == [.valueIsLabel, .valueIsLabel])
    }

    @Test("Placeholders are not values")
    func placeholders() {
        let result = Self.verify([Line(label: "Volk", value: "-"), Line(label: "Stufe", value: "none")])
        #expect(result.rejected.map(\.reason) == [.placeholderValue, .placeholderValue])
    }

    @Test("A label is kept once per sheet")
    func duplicates() {
        let twice = Self.verify([Line(label: "Volk", value: "Zwerg"), Line(label: "volk:", value: "Zwerg")])
        #expect(twice.pairs.count == 1)
        #expect(twice.rejected.map(\.reason) == [.duplicate])
        let before = Self.verify([Line(label: "Volk", value: "Zwerg")], seen: ["volk"])
        #expect(before.pairs.isEmpty)
    }

    // MARK: Rows

    @Test("Pieces are rows from top to bottom and left to right")
    func rows() {
        typealias Piece = CharacterSheetTextReader.Piece
        let pieces = [
            Piece(text: "8", minX: 300, midY: 500, height: 12),
            Piece(text: "Zwerg", minX: 100, midY: 700, height: 12),
            Piece(text: "STUFE", minX: 200, midY: 503, height: 10),
            Piece(text: "VOLK:", minX: 20, midY: 702, height: 10),
            Piece(text: "KÖRPER", minX: 20, midY: 499, height: 10),
        ]
        #expect(CharacterSheetTextReader.rows(from: pieces) == "VOLK:   Zwerg\nKÖRPER   STUFE   8")
    }

    // MARK: Windows

    @Test("Windows split between rows and keep the page number")
    func windows() {
        let rows = (1...10).map { "Row \($0) 0123456789" }.joined(separator: "\n")
        let windows = CharacterSheetPairExtractor.windows(
            for: [CharacterPdfPage(number: 2, text: rows), CharacterPdfPage(number: 3, text: "Short")],
            maximumCharacters: 70
        )
        #expect(windows.allSatisfy { $0.text.count <= 70 })
        #expect(windows.dropLast().allSatisfy { $0.page == 2 })
        #expect(windows.last == .init(page: 3, text: "Short"))
        #expect(windows.dropLast().map(\.text).joined(separator: "\n") == rows)
    }
}

#endif

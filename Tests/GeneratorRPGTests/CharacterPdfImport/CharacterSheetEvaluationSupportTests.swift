// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import CoreText
import Foundation
import Testing

@testable import GeneratorRPG

/// The evaluation's own parts (ground truth, scoring, OCR reading order) have to be right before
/// its numbers mean anything.
@Suite("Character sheet evaluation support")
@MainActor
struct CharacterSheetEvaluationSupportTests {
    private typealias Found = CharacterImportScoring.Found

    // MARK: Ground truth

    @Test("Expected values are strings, numbers or lists of accepted spellings")
    func decodesExpectation() throws {
        let json = """
        {
          "language": "German",
          "expected": { "Name": "Brakka", "Rasse": ["Zwerg", "Dwarf"], "Stärke": 17, "Gewicht": 62.5 },
          "template": { "sections": [ { "entries": [
            { "name": "Name" }, { "name": "Stärke", "kind": "number", "dice": true } ] } ] }
        }
        """
        let expectation = try JSONDecoder().decode(CharacterSheetExpectation.self, from: Data(json.utf8))
        #expect(expectation.language == "German")
        #expect(expectation.expected["Name"]?.values == ["Brakka"])
        #expect(expectation.expected["Rasse"]?.values == ["Zwerg", "Dwarf"])
        #expect(expectation.expected["Stärke"]?.values == ["17"])
        #expect(expectation.expected["Gewicht"]?.values == ["62.5"])
        let entries = try #require(expectation.template?.template.sections.first?.entries)
        #expect(entries.map(\.name) == ["Name", "Stärke"])
        #expect(entries[0].kind == .text)
        #expect(entries[1].kind == .number)
        #expect(entries[1].supportsDice)
    }

    // MARK: Scoring

    @Test("Right, wrong, missing and invented values are told apart")
    func scores() {
        let expected = ["Name": ["Brakka Ironfist"], "Stärke": ["17"], "Rasse": ["Zwerg", "Dwarf"], "Klasse": ["Krieger"]]
        let found = [
            Found(name: "Name", value: "brakka  ironfist", isExtra: false),
            Found(name: "Stärke", value: "18", isExtra: false),
            Found(name: "Rasse", value: "Dwarf", isExtra: false),
            Found(name: "Gold", value: "Heldenbogen", isExtra: false),
            Found(name: "Alter", value: "41", isExtra: true),
        ]
        let score = CharacterImportScoring.score(expected: expected, found: found)
        #expect(score.right == ["Name", "Rasse"])
        #expect(score.wrong == ["Stärke = 18"])
        #expect(score.missing == ["Klasse"])
        #expect(score.invented == ["Gold = Heldenbogen"])
        #expect(score.extras == 1)
        #expect(!score.isClean)
        #expect(score.precision == 0.5)
    }

    @Test("A name the sheet does not give is an invention, even a real word of the sheet")
    func inventedName() {
        let score = CharacterImportScoring.score(
            expected: ["Rasse": ["Mensch"]],
            found: [Found(name: "Name", value: "Heldenbogen", isExtra: false), Found(name: "Rasse", value: "Mensch", isExtra: false)]
        )
        #expect(score.invented == ["Name = Heldenbogen"])
        #expect(score.right == ["Rasse"])
    }

    @Test("Values compare without case, accents, spacing, link addresses and a decimal comma")
    func normalization() {
        #expect(CharacterImportScoring.normalized("  Ärger   Mut. ") == CharacterImportScoring.normalized("arger mut"))
        #expect(CharacterImportScoring.normalized("31,5") == "31.5")
        let score = CharacterImportScoring.score(
            expected: ["Zauber": ["Feuerball"]],
            found: [Found(name: "Zauber", value: "[Feuerball](masterrpg://table/1)", isExtra: false)]
        )
        #expect(score.right == ["Zauber"])
    }

    @Test("An empty run has nothing wrong")
    func emptyRun() {
        let score = CharacterImportScoring.score(expected: ["Name": ["A"]], found: [])
        #expect(score.isClean)
        #expect(score.precision == 1)
        #expect(score.missing == ["Name"])
    }

    // MARK: Text recall

    @Test("A number is only found as a whole number")
    func wholeNumbers() {
        #expect(CharacterImportScoring.isPresent("14", in: "Stärke 14  Mut 12"))
        #expect(!CharacterImportScoring.isPresent("1", in: "Stärke 14  Mut 12"))
        #expect(CharacterImportScoring.isPresent("1", in: "Stufe 1"))
        #expect(CharacterImportScoring.isPresent("Brakka Ironfist", in: "Name:  BRAKKA\nIronfist".replacingOccurrences(of: "\n", with: " ")))
        #expect(!CharacterImportScoring.isPresent("", in: "text"))
    }

    @Test("The expected entries a text holds")
    func available() {
        let text = "Name: Brakka\nStärke 17"
        #expect(CharacterImportScoring.available(expected: ["Name": ["Brakka"], "Stärke": ["17"], "Mut": ["12"]], in: text) == ["Name", "Stärke"])
    }

    // MARK: OCR

    /// A picture of two lines of text, read back by Vision: the reading path of scans and photos.
    @Test("Text in a picture is read in reading order")
    func readsPicture() async throws {
        let image = try #require(Self.image(of: ["Name: Brakka Ironfist", "Strength 17"]))
        let text = try await CharacterSheetTextReader.recognizedText(image: image)
        let lines = text.split(separator: "\n").map { CharacterImportScoring.normalized(String($0)) }
        #expect(lines.count == 2, "\(text)")
        #expect(lines.first?.contains("brakka") == true, "\(text)")
        #expect(lines.last?.contains("17") == true, "\(text)")
    }

    private static func image(of lines: [String]) -> CGImage? {
        let width = 1400, height = 400
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("Helvetica" as CFString, 80, nil)
        for (index, line) in lines.enumerated() {
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
            ]
            let text = CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: attributes))
            context.textPosition = CGPoint(x: 60, y: CGFloat(height - 140 - index * 140))
            CTLineDraw(text, context)
        }
        return context.makeImage()
    }
}

#endif

// @copyright André Trettin

#if !os(tvOS)

import Foundation
import Testing

@testable import GeneratorRPG

/// The small text checks the reader and the phases share.
@Suite("Character sheet text checks")
struct CharacterSheetTextChecksTests {
    typealias Checks = CharacterSheetPairVerifier

    @Test("A colon after the label is dropped")
    func trimsLabels() {
        #expect(Checks.trimmedLabel("  VOLK: ") == "VOLK")
        #expect(Checks.trimmedLabel("Name =") == "Name")
        #expect(Checks.trimmedLabel("Stärke") == "Stärke")
    }

    @Test("Text is folded without case, accents and width, a decimal comma as a point")
    func folds() {
        #expect(Checks.folded("  Stärke   3,5 ") == "starke 3.5")
    }

    @Test("A printed formula is a caption, not a value")
    func formulaCaptions() {
        #expect(Checks.looksLikeFormulaCaption("KÖR+HÄ+PA"))
        #expect(Checks.looksLikeFormulaCaption("(AGI/2)+1"))
        #expect(!Checks.looksLikeFormulaCaption("Zwerg"))
        #expect(!Checks.looksLikeFormulaCaption("1W6+2"))
    }

    @Test("Placeholders are not values")
    func placeholders() {
        for text in ["", "-", "___", "n/a", "keine"] { #expect(Checks.isPlaceholder(text), "\(text)") }
        #expect(!Checks.isPlaceholder("Zwerg"))
    }

    @Test("A plain number is a number, a plus sign and text are not")
    func numbers() {
        #expect(CharacterSheetEntries.normalizedNumber("12") == "12")
        #expect(CharacterSheetEntries.normalizedNumber("3,5") == "3.5")
        #expect(CharacterSheetEntries.normalizedNumber("-2") == "-2")
        #expect(CharacterSheetEntries.normalizedNumber("12 (1W6)") == nil)
        #expect(CharacterSheetEntries.entry(name: "Mod", value: "+2").kind == .text)
        #expect(CharacterSheetEntries.entry(name: "Stärke", value: "14").kind == .number)
    }
}

#endif

// @copyright André Trettin

import Foundation
import Testing

@testable import GeneratorRPG

/// How the titles of an Adventure made from a PDF are written.
@Suite("Title case of the names of a PDF")
struct AdventureTitleCaseTests {
    @Test("Titles in capitals are written word by word, small words in lowercase", arguments: [
        ("ERDGESCHOSS", "Erdgeschoss"),
        ("DER TURM VON BARCAMAR", "Der Turm von Barcamar"),
        ("ZufaLLsEreignisse", "Zufallsereignisse"),
        ("Der TuRM von Barcamar", "Der Turm von Barcamar"),
        ("  Die   Halle ", "Die Halle")
    ])
    func words(printed: String, written: String) {
        #expect(AdventureTitleCase.normalized(printed) == written)
    }

    @Test("A title that is written right is not touched, and neither is a capitalized name inside it")
    func untouched() {
        #expect(AdventureTitleCase.normalized("Die Halle von Barcamar") == "Die Halle von Barcamar")
        #expect(AdventureTitleCase.normalized("Das Auge des NSC") == "Das Auge des NSC")
    }

    @Test("Abbreviations of stats and dice stay as printed", arguments: [
        ("KÖR UND AGI", "KÖR und AGI"),
        ("WERTE FÜR HP UND AC", "Werte für HP und AC"),
        ("W20 TABELLE", "W20 Tabelle")
    ])
    func abbreviations(printed: String, written: String) {
        #expect(AdventureTitleCase.normalized(printed) == written)
    }

    @Test("A number in front starts no title; capitals next to written words are written too", arguments: [
        ("8. DER ÜBUNGSRAUM", "8. Der Übungsraum"),
        ("13 DIE HALLE DER ASCHE", "13 Die Halle der Asche"),
        ("WÄCHTERGOLEM IN SILBERSTEIN", "Wächtergolem in Silberstein"),
        ("MOD. ERKENNTNISSE AUS DEN UNTERLAGEN", "MOD. Erkenntnisse aus den Unterlagen"),
        ("EIN Abenteuer FÜR CHARAKTERe DER STUFE", "Ein Abenteuer für Charaktere der Stufe"),
        ("Magier: ARATHOS und SPÄ 8", "Magier: Arathos und SPÄ 8")
    ])
    func numbersAndHeadingWords(printed: String, written: String) {
        #expect(AdventureTitleCase.normalized(printed) == written)
    }

    @Test("Capitals inside a word are found; abbreviations, digits and well-written names are not")
    func innerCapitals() {
        #expect(AdventureTitleCase.wordsWithInnerCapitals(in: "Der TuRM von Barcamar") == ["TuRM"])
        #expect(AdventureTitleCase.wordsWithInnerCapitals(in: "Die Halle-GroSSe") == ["GroSSe"])
        #expect(AdventureTitleCase.wordsWithInnerCapitals(in: "KÖR und AGI, W20 und EB1").isEmpty)
        #expect(AdventureTitleCase.wordsWithInnerCapitals(in: "Die Halle von Barcamar").isEmpty)
        // What `normalized` repairs is gone afterwards.
        #expect(AdventureTitleCase.wordsWithInnerCapitals(in: AdventureTitleCase.normalized("ZufaLLsEreignisse am TuRM")).isEmpty)
    }

    @Test("The parts of a picture name are written one by one")
    func pictureNames() {
        #expect(AdventureTitleCase.normalized("Asche der Drachen – GRUFT VON CRIMLAK") == "Asche der Drachen – Gruft von Crimlak")
    }
}

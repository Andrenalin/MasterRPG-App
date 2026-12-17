// @copyright André Trettin

import Foundation
import Testing

@testable import GeneratorRPG

@Suite("Adventure PDF text cleaner")
struct AdventureTextCleanerTests {
    @Test("Pictures, soft hyphens, ligature glyphs and odd spaces are cleaned from a line")
    func invisibleCharactersAreRemoved() {
        let cleaned = AdventureTextCleaner.cleaned("\u{FFFC}Die\u{00A0}Schla\u{00AD}cht\u{FB01}ndet\u{200B}  statt")

        #expect(cleaned.text == "Die Schlachtfindet statt")
    }

    @Test("Characters of a symbol font are counted and a leading one becomes a bullet")
    func symbolFontCharacters() {
        let cleaned = AdventureTextCleaner.cleaned("\u{F0B7} Kerze \u{FFFD}")

        #expect(cleaned.text == "• Kerze")
        #expect(cleaned.privateUseCount == 1)
        #expect(cleaned.replacementCount == 1)
    }

    @Test("A title with a space between its letters is collapsed when gaps mark the words")
    func letterSpacedTitle() {
        #expect(AdventureTextCleaner.cleaned("D A S  A B E N T E U E R").text == "DAS ABENTEUER")
        // Without gaps nothing says where a word ends: the line stays.
        #expect(AdventureTextCleaner.cleaned("D A S A B E N T E U E R").text == "D A S A B E N T E U E R")
    }

    @Test("Table of contents leaders become a space")
    func leaders() {
        #expect(AdventureTextCleaner.cleaned("Pirat ......46").text == "Pirat 46")
    }

    @Test("A word broken at the end of a line is whole again")
    func hyphenationIsJoined() {
        #expect(AdventureTextCleaner.joined("liegen auf den jeweiligen Werk-", "bänken.") == "liegen auf den jeweiligen Werkbänken.")
        #expect(AdventureTextCleaner.joined("Ritterrüstungen mit Lang-", "schwertern flankiert.") == "Ritterrüstungen mit Langschwertern flankiert.")
    }

    @Test("A hyphen stays before a capital letter or a conjunction")
    func meaningfulHyphensStay() {
        #expect(AdventureTextCleaner.joined("um eine Fallen-", "Schriftrolle, die") == "um eine Fallen-Schriftrolle, die")
        #expect(AdventureTextCleaner.joined("Kultur-", "und Klassenbonus") == "Kultur- und Klassenbonus")
    }

    @Test("A dash or a minus at the end of a line is no hyphenation")
    func dashesAreNotHyphenation() {
        #expect(AdventureTextCleaner.joined("Zauber Öffnen (SW:", "-4) geöffnet") == "Zauber Öffnen (SW: -4) geöffnet")
        #expect(AdventureTextCleaner.joined("das Tor –", "ein Fehler") == "das Tor – ein Fehler")
        #expect(AdventureTextCleaner.joined("Probe auf", "Bemerken") == "Probe auf Bemerken")
    }

    @Test("What ends a sentence")
    func sentenceEnds() {
        #expect(AdventureTextCleaner.endsSentence("Es regnet."))
        #expect(AdventureTextCleaner.endsSentence("Er rief „Halt!“"))
        #expect(AdventureTextCleaner.endsSentence("Werte (siehe Anhang)."))
        #expect(AdventureTextCleaner.endsSentence("Erfahrungspunkte:"))
        #expect(!AdventureTextCleaner.endsSentence("Die SC betreten den"))
    }

    @Test("A paragraph continues when the next starts in lowercase or with a comma")
    func continuation() {
        #expect(AdventureTextCleaner.startsLowercase("und greifen die SC an."))
        #expect(AdventureTextCleaner.startsLowercase(", Kletterausrüstung"))
        #expect(!AdventureTextCleaner.startsLowercase("Die SC stehen"))
        #expect(!AdventureTextCleaner.startsLowercase("„Halt!“"))
    }

    @Test("Page numbers are recognized")
    func pageNumbers() {
        for text in ["12", "Seite 12", "- 12 -", "12 / 40", "S. 7", "Page 3 of 9"] {
            #expect(AdventureTextCleaner.isPageNumber(text), "\(text)")
        }
        for text in ["12 Goblins", "Kapitel 3", "2W20"] {
            #expect(!AdventureTextCleaner.isPageNumber(text), "\(text)")
        }
    }

    @Test("Letter counts ignore case, hyphens, spaces and ligatures")
    func letterCounts() {
        let a = AdventureTextCleaner.letterCounts("Werk-\nbänken \u{FB01}nden")
        let b = AdventureTextCleaner.letterCounts("Werkbänken finden")

        #expect(a == b)
    }
}

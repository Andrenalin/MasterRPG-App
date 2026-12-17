// @copyright André Trettin

#if !os(tvOS)

import Foundation
import Testing

@testable import GeneratorRPG

/// The language line at the end of the Ask AI prompt: the request's language, not the sheet index's.
@Suite("Generator request language")
struct GeneratorRequestLanguageTests {
    @Test("A German request is told German, an English one English")
    func languageLine() {
        #expect(GeneratorRequestLanguage.answerLine(for: "Gib mir zwei überraschende Wendungen für den zweiten Akt.") == "Write the answer in German.")
        #expect(GeneratorRequestLanguage.answerLine(for: "Give me two surprising twists for the second act.") == "Write the answer in English.")
    }

    @Test("A request whose language is not clear gets no language line")
    func unclearLanguage() {
        #expect(GeneratorRequestLanguage.name(of: "") == nil)
        #expect(GeneratorRequestLanguage.answerLine(for: "").isEmpty)
    }

    @Test("The language of a refinement is read from the entry, not from the fixed English sentence")
    func refinementLanguage() {
        let message = GeneratorController.refineMessage(
            name: "Verlassene Mühle",
            content: "Die Mühle steht seit Jahren leer. Nachts flackern seltsame Lichter in den Fenstern."
        )

        #expect(GeneratorRequestLanguage.answerLine(forRequest: message) == "Write the answer in German.")
        #expect(!GeneratorRequestLanguage.languageText(ofRequest: message).contains(GeneratorController.refineRequest))
    }
}

#endif

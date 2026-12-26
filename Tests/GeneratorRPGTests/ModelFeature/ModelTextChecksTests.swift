// @copyright André Trettin

#if !os(tvOS)

import Foundation
import NaturalLanguage
import Testing

@Suite("Model feature checks")
struct ModelTextChecksTests {
    @Test("A verdict counts what held and keeps what did not")
    func verdict() {
        var verdict = ModelRunVerdict()
        #expect(verdict.score == 0)
        verdict.check(true, "not kept")
        verdict.check(false, "no title")
        #expect(verdict.checked == 2)
        #expect(verdict.held == 1)
        #expect(verdict.problems == ["no title"])
        #expect(verdict.score == 0.5)
    }

    @Test("A sentence is read as its language")
    func language() {
        #expect(ModelTextChecks.isWritten(in: .german, "Die alte Mühle steht am Fluss und niemand traut sich hinein."))
        #expect(!ModelTextChecks.isWritten(in: .german, "The old mill stands by the river and nobody dares to go in."))
    }

    @Test("Names that only differ in case or diacritics are the same")
    func distinct() {
        #expect(ModelTextChecks.areDistinct(["The Mill", "The Forge"]))
        #expect(!ModelTextChecks.areDistinct(["Mühle", "muhle"]))
        #expect(!ModelTextChecks.areDistinct(["The Mill", "the  mill!"]))
    }

    @Test("Dice notation and bonuses are game numbers", arguments: ["2W6 Heilung", "a 1d20 table", "sword +2", "+1 ring"])
    func gameNumbers(_ text: String) {
        #expect(ModelTextChecks.hasGameNumbers(text))
    }

    @Test("A plain count is no game number", arguments: ["5 gold coins", "a map of the 3rd floor", "Zwölf Kerzen", "a well-worn coin"])
    func plainNumbers(_ text: String) {
        #expect(!ModelTextChecks.hasGameNumbers(text))
    }

    @Test("A chat opening is found", arguments: ["Sure, here is a name", "Here are three taverns:", "Natürlich! Der Wirt", "Gerne: ein Wirt"])
    func chat(_ text: String) {
        #expect(ModelTextChecks.opensLikeChat(text))
    }

    @Test("Content that merely starts with the letters of a chat phrase is no chat", arguments: ["Surefoot the halfling", "Klara runs the inn", "Hereford stables"])
    func noChat(_ text: String) {
        #expect(!ModelTextChecks.opensLikeChat(text))
    }

    @Test("Recall counts the words of the source that are in the text")
    func recall() {
        #expect(ModelTextChecks.recall(of: "The old mill", in: "the OLD mill burns") == 1)
        #expect(ModelTextChecks.recall(of: "old mill river forge", in: "old mill") == 0.5)
        #expect(ModelTextChecks.recall(of: "", in: "anything") == 1)
    }
}

#endif

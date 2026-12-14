// @copyright André Trettin

#if !os(tvOS)

import Testing

@testable import GeneratorRPG

@Suite("Photo summary language")
struct PhotoSummaryLanguageTests {

    @Test("The English name of an offered language is its code; another name has none")
    func codes() {
        #expect(PhotoSummaryLanguage.code(forEnglishName: "German") == "de")
        #expect(PhotoSummaryLanguage.code(forEnglishName: "English") == "en")
        #expect(PhotoSummaryLanguage.code(forEnglishName: "Klingon") == nil)
    }

    @Test("A description in English is not German; one in German is")
    func descriptionLanguage() {
        let english = "An elven figure stands at the foot of a huge rock. She wears long black clothes and has long hair."
        let german = "Eine elfische Gestalt steht am Fuße eines riesigen Felsens. Sie trägt lange schwarze Kleidung."
        #expect(!PhotoSummaryLanguage.isWritten(english, in: "de"))
        #expect(PhotoSummaryLanguage.isWritten(german, in: "de"))
        #expect(PhotoSummaryLanguage.isWritten(english, in: "en"))
        #expect(!PhotoSummaryLanguage.isWritten(german, in: "en"))
    }

    @Test("Nothing to judge, or too little to tell, passes")
    func undecided() {
        #expect(PhotoSummaryLanguage.isWritten("", in: "de"))
        #expect(PhotoSummaryLanguage.isWritten("   ", in: "de"))
    }

    @Test("English title and tags are found in a German analysis")
    func titleAndTags() {
        let english = PhotoSummaryAnalysis(
            title: "Elf on Cliffside", summary: "Eine elfische Gestalt steht am Fuße eines Felsens.",
            tags: ["Landscape", "Figure", "Rock", "Mist"]
        )
        let german = PhotoSummaryAnalysis(
            title: "Elfe am Felsen", summary: "Eine elfische Gestalt steht am Fuße eines Felsens.",
            tags: ["Landschaft", "Figur", "Fels", "Nebel"]
        )
        #expect(!PhotoSummaryLanguage.areTitleAndTagsWritten(english, in: "de"))
        #expect(PhotoSummaryLanguage.areTitleAndTagsWritten(german, in: "de"))
    }

    @Test("The prompts name the language and carry the text that is translated")
    func prompts() {
        let summary = PhotoSummaryLanguage.summaryPrompt("A tower in the mist.", language: "German")
        #expect(summary.contains("into German"))
        #expect(summary.contains("A tower in the mist."))

        let rest = PhotoSummaryLanguage.titleAndTagsPrompt(
            title: "Tower", tags: ["Ruin", "Mist"], summary: "Ein Turm im Nebel.", language: "German"
        )
        #expect(rest.contains("Title: Tower"))
        #expect(rest.contains("Tags: Ruin, Mist"))
        #expect(rest.contains("Description: Ein Turm im Nebel."))
        #expect(rest.contains("in German"))
    }
}

#endif

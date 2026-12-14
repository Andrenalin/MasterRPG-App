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

        let title = PhotoSummaryLanguage.titlePrompt(title: "Tower", summary: "Ein Turm im Nebel.", language: "German")
        #expect(title.contains("Description: Ein Turm im Nebel."))
        #expect(title.contains("in German"))

        let tags = PhotoSummaryLanguage.tagsPrompt(tags: ["Ruin", "Mist"], summary: "Ein Turm im Nebel.", language: "German")
        #expect(tags.contains("Write 2 short keywords in German"))
        #expect(tags.contains("Keywords in another language: Ruin, Mist"))
        #expect(tags.contains("Description: Ein Turm im Nebel."))
    }

    @Test("A title is read from the answer with or without a label, bullet or quotes")
    func titleAnswers() {
        #expect(PhotoSummaryLanguage.title(fromAnswer: "Turm aus Stein") == "Turm aus Stein")
        #expect(PhotoSummaryLanguage.title(fromAnswer: "Titel: Wappen des Verlieses  \n") == "Wappen des Verlieses")
        #expect(PhotoSummaryLanguage.title(fromAnswer: "\n\"Der Steinturm\"") == "Der Steinturm")
        #expect(PhotoSummaryLanguage.title(fromAnswer: "- Der Steinturm.") == "Der Steinturm")
        #expect(PhotoSummaryLanguage.title(fromAnswer: "2. Stock") == "2. Stock")
        #expect(PhotoSummaryLanguage.title(fromAnswer: "Turm: Eingang") == "Eingang")
        #expect(PhotoSummaryLanguage.title(fromAnswer: "   \n") == nil)
        #expect(PhotoSummaryLanguage.title(fromAnswer: "Hier ist ein Titel mit viel zu vielen Wörtern für ein Foto") == nil)
    }

    @Test("Tags are read from commas or lines, without labels, bullets, numbers, quotes and doubles")
    func tagAnswers() {
        #expect(PhotoSummaryLanguage.tags(fromAnswer: "Fantasy, Turm, Wald, Schatten") == ["Fantasy", "Turm", "Wald", "Schatten"])
        #expect(PhotoSummaryLanguage.tags(fromAnswer: "Schlagwörter: Turm, Wald, Nebel") == ["Turm", "Wald", "Nebel"])
        #expect(PhotoSummaryLanguage.tags(fromAnswer: "- Turm\n- Wald\n- \"Nebel\"") == ["Turm", "Wald", "Nebel"])
        #expect(PhotoSummaryLanguage.tags(fromAnswer: "Turm, turm, Wald, Wald") == ["Turm", "Wald"])
        #expect(PhotoSummaryLanguage.tags(fromAnswer: "Turm, ein sehr langer Satz als Schlagwort, Wald") == ["Turm", "Wald"])
        #expect(PhotoSummaryLanguage.tags(fromAnswer: "").isEmpty)
    }
}

#endif

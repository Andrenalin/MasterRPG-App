// @copyright André Trettin

#if !os(tvOS)

import Foundation
import Testing

@testable import GeneratorRPG

/// The use context (purpose, place, genre) of a table goes into its tags after the model's first
/// tags, so the stored tags say where and why the table is rolled even when the entries never do.
@Suite("Table use context tags")
struct TableUseContextTests {
    @Test("Purpose, place and genre become tag candidates in that order")
    func candidatesInOrder() {
        let context = TableUseContext(purpose: "Travel", place: "Mountains", genre: .fantasy)

        #expect(context.tagCandidates(outputLanguage: "English") == ["Travel", "Mountains", "Fantasy"])
    }

    @Test("The genre is named in the output language")
    func genreInOutputLanguage() {
        let context = TableUseContext(purpose: "Beute", place: "Ruinen", genre: .postApocalyptic)

        #expect(context.tagCandidates(outputLanguage: "German") == ["Beute", "Ruinen", "Endzeit"])
        #expect(TableGenre.scienceFiction.name(in: "Klingon") == "Science fiction")
    }

    @Test("Every genre has a name in every output language", arguments: TableGenre.allCases)
    func everyGenreNamed(genre: TableGenre) {
        for language in MapPlaceKind.languages {
            #expect(!genre.name(in: language).isEmpty)
            #expect(genre.name(in: language) != genre.rawValue, "\(genre) has no name in \(language)")
        }
    }

    @Test("Empty answers, sentences and long phrases are no candidates")
    func unusableAnswers() {
        let context = TableUseContext(
            purpose: "  ",
            place: "In the high mountains far from any town",
            genre: .horror
        )

        #expect(context.tagCandidates(outputLanguage: "English") == ["Horror"])
    }

    @Test("Answers are trimmed of spaces and surrounding punctuation")
    func trimmedAnswers() {
        let context = TableUseContext(purpose: " Travel. ", place: "\"Desert\"", genre: .western)

        #expect(context.tagCandidates(outputLanguage: "English") == ["Travel", "Desert", "Western"])
    }

    @Test("The context goes after the model's first two tags and the cap cuts entry details")
    func mergedOrder() {
        let context = TableUseContext(purpose: "Travel", place: "Mountains", genre: .fantasy)

        let tags = TableSummaryAnalyzer.storedTags(
            ["Encounter", "Weather", "Snow", "Wind", "Visibility"],
            context: context, title: "Weather Effects", outputLanguage: "English"
        )

        #expect(tags == ["Encounter", "Weather", "Travel", "Mountains", "Fantasy"])
    }

    @Test("A context answer that repeats a tag or the title is dropped")
    func mergedCleaning() {
        let context = TableUseContext(purpose: "Encounters", place: "Forest", genre: .fantasy)

        let tags = TableSummaryAnalyzer.storedTags(
            ["Encounters", "Wolf", "Bandits", "Treant"], context: context, title: "Forest", outputLanguage: "English"
        )

        #expect(tags == ["Encounters", "Wolf", "Fantasy", "Bandits", "Treant"])
    }

    @Test("A banned word in a context answer drops it")
    func bannedWordAnswer() {
        let context = TableUseContext(purpose: "Rumors", place: "Urban Setting", genre: .cyberpunk)

        let tags = TableSummaryAnalyzer.storedTags(
            ["Rumors", "Starport", "Smugglers"], context: context, title: "Dockside Gossip", outputLanguage: "English"
        )

        #expect(tags == ["Rumors", "Starport", "Cyberpunk", "Smugglers"])
    }

    @Test("A generated tag with more than three words is dropped, with or without a context")
    func longGeneratedTag() {
        let generated = ["Gerüchte", "Gerüchte über Kapelle Steinbruch Archiv Markt", "Stadt", "Mittelalter"]

        #expect(
            TableSummaryAnalyzer.storedTags(generated, context: nil, title: "Gerüchte aus der Stadt", outputLanguage: "German")
                == ["Gerüchte", "Stadt", "Mittelalter"]
        )
        let context = TableUseContext(purpose: "Gerüchte sammeln", place: "Dorf", genre: .fantasy)
        #expect(
            TableSummaryAnalyzer.storedTags(generated, context: context, title: "Gerüchte aus der Stadt", outputLanguage: "German")
                == ["Gerüchte", "Stadt", "Gerüchte sammeln", "Dorf", "Fantasy"]
        )
    }

    @Test("Without a context the model's tags are stored as before")
    func withoutContext() {
        let generated = ["Loot", "Magic Items", "Gems", "Treasure Hoard"]

        #expect(
            TableSummaryAnalyzer.storedTags(generated, context: nil, title: "Treasure Hoard", outputLanguage: "English")
                == TableSummaryAnalyzer.storedTags(generated, title: "Treasure Hoard")
        )
    }
}

#endif

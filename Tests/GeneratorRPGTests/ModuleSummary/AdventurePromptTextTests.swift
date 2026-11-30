// @copyright André Trettin

#if !os(tvOS)

import CoreRPG
import Foundation
import Testing

@testable import GeneratorRPG

/// The adventure text the model sees: the scenes in the formatter's line format without the
/// sentences that only name the level or the party size. No Apple Intelligence needed.
@Suite("Adventure prompt text")
struct AdventurePromptTextTests {

    @Test("A story without party facts keeps its name and scene lines")
    func storyKept() {
        let text = """
        Adventure: The Sunken Bell

        - Start: A priest asks the heroes to find the bell.
        - The lake: The bell lies under the ice.
        """
        #expect(AdventurePromptText.reshaped(text) == text)
    }

    @Test("Without a name no name line is written")
    func noName() {
        let reshaped = AdventurePromptText.reshaped("- Start: A priest asks for help.")
        #expect(reshaped == "- Start: A priest asks for help.")
    }

    @Test("A scene that only names level and party size is left out")
    func partySceneDropped() {
        let text = """
        - Start: A priest asks for help.
        - Notes: For 3-5 characters of levels 2 to 4.
        """
        #expect(AdventurePromptText.reshaped(text) == "- Start: A priest asks for help.")
    }

    @Test("Party sentences go, the story sentences of the same scene stay")
    func partySentenceDropped() {
        let text = "- Start: Für 3 bis 5 Helden der Stufen 5 bis 8. Ein Priester bittet um Hilfe."
        #expect(AdventurePromptText.reshaped(text) == "- Start: Ein Priester bittet um Hilfe.")
    }

    @Test("A scene named only by its party size is left out")
    func partyNameDropped() {
        let text = "- Start: A priest asks for help.\n- For 4 PCs"
        #expect(AdventurePromptText.reshaped(text) == "- Start: A priest asks for help.")
    }

    @Test("Party sentences", arguments: [
        "For 3-5 characters of levels 2 to 4.",
        "Written for four to six player characters.",
        "A 1st-level adventure for a party of four.",
        "Für eine Gruppe von vier Spielercharakteren der 9. Stufe.",
        "Level: 7"
    ])
    func partySentences(sentence: String) {
        #expect(AdventurePromptText.isPartySentence(sentence))
    }

    @Test("Story sentences stay", arguments: [
        "Two heroes of old lie buried here.",
        "Sieben verschüttete Bergleute warten.",
        "The party climbs to the 2nd level of the tower.",
        "Written for 4 PCs, the tale follows a long war between two kingdoms over a stolen crown and a broken oath."
    ])
    func storySentences(sentence: String) {
        #expect(!AdventurePromptText.isPartySentence(sentence))
    }

    @Test("Sentences break after a number only when a new sentence starts")
    func sentences() {
        #expect(AdventurePromptText.sentences(in: "Für Helden der 9. Stufe. Der Wald brennt! Wer war es?") == [
            "Für Helden der 9. Stufe.", "Der Wald brennt!", "Wer war es?"
        ])
        #expect(AdventurePromptText.sentences(in: "Charaktere der Stufe 3. Die Mine ist eingestürzt.") == [
            "Charaktere der Stufe 3.", "Die Mine ist eingestürzt."
        ])
        #expect(AdventurePromptText.sentences(in: "Stufen 3.-5. Stufe") == ["Stufen 3.-5. Stufe"])
    }

    @Test("Continuation lines stay with their scene")
    func continuation() {
        let parsed = AdventurePromptText.parsed("- Start: First line.\nSecond line.\n- End")
        #expect(parsed.name == nil)
        #expect(parsed.scenes == [
            AdventurePromptText.Scene(name: "Start", content: "First line.\nSecond line."),
            AdventurePromptText.Scene(name: "End", content: "")
        ])
    }

    @Test("A text without scene lines is passed on as it is")
    func freeText() {
        let text = "A long story without any scene list. For 4 PCs."
        #expect(AdventurePromptText.reshaped(text) == text)
    }

    @Test("Evaluation adventures: the story keeps every scene but no party facts", arguments: ModuleSummaryFixture.adventures)
    func fixtures(fixture: ModuleSummaryFixture) {
        let reshaped = AdventurePromptText.reshaped(fixture.entriesText)
        let facts = AdventurePartyFacts(text: reshaped)
        #expect(facts.levels == nil)
        #expect(facts.characters == nil)
        let storyScenes = AdventurePromptText.parsed(fixture.entriesText).scenes.compactMap(AdventurePromptText.withoutPartyFacts)
        // Only a scene that is nothing but a party sentence goes; one that tells more keeps its story.
        #expect(storyScenes.count == fixture.entries.filter { !AdventurePromptText.isPartySentence($0.content) }.count)
        #expect(reshaped.contains("- \(fixture.entries[0].name): "))
        if !fixture.itemName.isEmpty {
            #expect(reshaped.hasPrefix("Adventure: \(fixture.itemName)\n"))
        }
    }
}

#endif

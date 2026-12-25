// @copyright André Trettin

#if canImport(Testing) && !os(tvOS)

import Testing

@testable import GeneratorRPG

/// The answers the small model gives for the conversations and scenes of a Solo Game.
@Suite("Story writer answers")
struct AdventureStoryWriterTests {
    private static let formats = [
        "**Person:** Old Berta  \n**Greeting:** Sit down.  \n**Question 1:** Who?  \n**Answer 1:** Nobody.",
        "**Person** – Old Berta\nGreeting – Sit down.\nQuestion 1 – Who?\nAnswer 1 – Nobody.",
        "**Person**  \nOld Berta\n**Greeting**\nSit down.\n**Question 1**\nWho?\n**Answer 1**\nNobody.",
        "Person – Old Berta\nBegrüßung – Sit down.\nFrage 1 – Who?\nAntwort 1 – Nobody."
    ]

    @Test("A conversation is read with a colon, a dash, labels on their own lines and German labels", arguments: formats)
    func talk(answer: String) {
        let talk = AdventureStoryWriter.parseTalk(answer)
        #expect(talk.person == "Old Berta")
        #expect(talk.greeting == "Sit down.")
        #expect(talk.exchanges == [AdventureTalk.Exchange(question: "Who?", answer: "Nobody.")])
        #expect(talk.secret == nil)
    }

    @Test("The person is named shortly, without what follows a comma or a dash and without open quotes", arguments: [
        ("Wirtin, Wirtin der „Zur Trunkenen Ziege", "Wirtin"), ("Wirtin – Wirtin des Teufels.", "Wirtin"),
        ("Der Wirt vom „Zum lachenden Eber", "Der Wirt vom Zum lachenden Eber")
    ])
    func person(written: String, name: String) {
        #expect(AdventureStoryWriter.parseTalk("Person: \(written)").person == name)
    }

    @Test("Quotes around a whole field go, those of what somebody says stay")
    func quotes() {
        #expect(AdventureStoryWriter.parseTalk("Greeting: \"Sit down.\"").greeting == "Sit down.")
        #expect(AdventureStoryWriter.parseTalk("Greeting: He says: “The bell remembers.”").greeting == "He says: “The bell remembers.”")
    }

    @Test("A question without an answer is left out, and a field over two lines is one")
    func incomplete() {
        let talk = AdventureStoryWriter.parseTalk("Question 1: Who?\nAnswer 2: Nobody.\nSecret: Under the stone,\nbehind the well.")
        #expect(talk.exchanges.isEmpty)
        #expect(talk.secret == "Under the stone, behind the well.")
    }

    @Test("A label that begins like another one is not mistaken for it")
    func scenes() {
        let scenes = AdventureStoryWriter.parseScenes(
            "Road success: You pass.\nRoad: A cart blocks the way.\nDetour name: The old mill.\nDetour: Its wheel still turns."
        )
        #expect(scenes.road == "A cart blocks the way.")
        #expect(scenes.roadSuccess == "You pass.")
        #expect(scenes.detourName == "The old mill")
        #expect(scenes.detour == "Its wheel still turns.")
        #expect(scenes.written.count == 4)
    }

    @Test("Text in another language than the story's is recognized")
    func language() {
        #expect(AdventureStoryWriter.isWritten("Ihr geht durch den dunklen Wald und hört eine Glocke läuten.", in: "German"))
        #expect(!AdventureStoryWriter.isWritten("You walk through the dark forest and hear a bell ringing.", in: "German"))
        #expect(!AdventureStoryWriter.isWritten("", in: "German"))
    }
}

#endif

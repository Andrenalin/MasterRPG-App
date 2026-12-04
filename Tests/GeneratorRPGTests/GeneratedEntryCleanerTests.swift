// @copyright André Trettin

#if !os(tvOS)

import Foundation
import Testing

@testable import GeneratorRPG

@Suite("Generated entry cleaner")
struct GeneratedEntryCleanerTests {
    private let cleaner = GeneratedEntryCleaner()

    private func entry(_ title: String, _ content: String) -> GeneratedEntryCleaner.Entry {
        .init(title: title, content: content)
    }

    // MARK: - Titles

    @Test("List numbers, markdown and trailing colons leave the title", arguments: [
        ("1. Tide Warden", "Tide Warden"),
        ("2) Tide Warden", "Tide Warden"),
        ("- Tide Warden", "Tide Warden"),
        ("**Tide Warden**", "Tide Warden"),
        ("## Tide Warden:", "Tide Warden"),
        ("**3. Tide Warden:**", "Tide Warden"),
        ("\"Tide Warden\"", "Tide Warden"),
        ("  Tide Warden.  ", "Tide Warden")
    ])
    func plainTitle(_ input: String, _ expected: String) {
        #expect(GeneratedEntryCleaner.plainTitle(input) == expected)
    }

    @Test("A number that belongs to the title stays")
    func numberInTitleStays() {
        #expect(GeneratedEntryCleaner.plainTitle("Room 3") == "Room 3")
        #expect(GeneratedEntryCleaner.plainTitle("3 Wishes") == "3 Wishes")
    }

    @Test("A sentence-like title is cut at the first separator and the rest moves to the content")
    func sentenceTitleIsCutAtSeparator() throws {
        let result = try #require(cleaner.cleaned(entry(
            "Old Tamsin: a retired net mender who knows every wreck in the bay",
            "She talks to the gulls."
        )))
        #expect(result.title == "Old Tamsin")
        #expect(result.content == "A retired net mender who knows every wreck in the bay\nShe talks to the gulls.")
    }

    @Test("A long title without separator is cut at the word limit and kept whole in the content")
    func longTitleWithoutSeparator() throws {
        let long = "The weathered keeper who guards the lamp room through every storm of winter"
        let result = try #require(cleaner.cleaned(entry(long, "A grim figure.")))
        #expect(result.title.split(separator: " ").count <= cleaner.maximumTitleWords)
        #expect(result.content.contains(long))
        #expect(result.content.hasSuffix("A grim figure."))
    }

    @Test("A short title is left alone")
    func shortTitleUnchanged() throws {
        let result = try #require(cleaner.cleaned(entry("Rumor: the well is cursed", "Villagers avoid it.")))
        #expect(result.title == "Rumor: the well is cursed")
        #expect(result.content == "Villagers avoid it.")
    }

    // MARK: - Content

    @Test("A chat opening leaves the content, the text after the colon stays")
    func chatOpeningIsRemoved() throws {
        let result = try #require(cleaner.cleaned(entry(
            "Smuggler",
            "Sure, here is a smuggler: A woman who sells lamp oil and secrets."
        )))
        #expect(result.content == "A woman who sells lamp oil and secrets.")
    }

    @Test("A chat opening on its own line leaves the content")
    func chatOpeningLineIsRemoved() throws {
        let result = try #require(cleaner.cleaned(entry("Smuggler", "Natürlich!\nEine Frau, die Lampenöl verkauft.")))
        #expect(result.content == "Eine Frau, die Lampenöl verkauft.")
    }

    @Test("A word that only starts like a chat phrase is content")
    func lookAlikeIsContent() throws {
        let result = try #require(cleaner.cleaned(entry("Höhlen", "Natürliche Höhlen durchziehen die Klippe.")))
        #expect(result.content == "Natürliche Höhlen durchziehen die Klippe.")
    }

    @Test("Braces and commas of the data format at the end of a text are removed")
    func strayBracesAreRemoved() throws {
        let result = try #require(cleaner.cleaned(entry("Reef", "A jagged coral outcrop hides a sunken archive.}, {")))
        #expect(result.content == "A jagged coral outcrop hides a sunken archive.")
    }

    // MARK: - Lists

    @Test("Entries without a title or without content are left out")
    func emptyEntriesAreDropped() {
        let result = cleaner.cleaned([
            entry("", "Text without a title."),
            entry("Title without text", "  \n "),
            entry("Good", "Good text."),
            entry("Chatter", "Sure, here you go.")
        ])
        #expect(result.map(\.title) == ["Good"])
    }

    @Test("A repeated title is merged into the first entry, also when only case or punctuation differs")
    func repeatedTitlesAreMerged() {
        let result = cleaner.cleaned([
            entry("1. Tide Warden", "First."),
            entry("**tide warden:**", "Second."),
            entry("Gull Caller", "Third.")
        ])
        #expect(result.map(\.title) == ["Tide Warden", "Gull Caller"])
        #expect(result.first?.content == "First.\nSecond.")
    }

    @Test("A title the sheet already has is left out")
    func existingTitlesAreDropped() {
        let result = cleaner.cleaned(
            [entry("Harbor town Saltmere", "Again."), entry("Old Mill", "New.")],
            existingTitles: ["harbor town saltmere"]
        )
        #expect(result.map(\.title) == ["Old Mill"])
    }

    @Test("Follow-up ideas move into the entry before them")
    func hooksMoveIntoThePreviousEntry() {
        let result = cleaner.cleaned([
            entry("Tide Warden", "Keeps the bell."),
            entry("Hooks: The bell rings by itself at low tide", "Nobody pulled the rope."),
            entry("Possible threads - Who pulled it?", "A stranger was seen.")
        ])
        #expect(result.map(\.title) == ["Tide Warden"])
        let content = result[0].content
        #expect(content.contains("Keeps the bell."))
        #expect(content.contains("The bell rings by itself at low tide"))
        #expect(content.contains("A stranger was seen."))
    }

    @Test("A list is limited to the entries needed, and the rest moves into the last entry")
    func listIsLimited() {
        let raw = (1...6).map { entry("Entry \($0)", "Text \($0).") }
        let limited = cleaner.cleaned(raw)
        #expect(limited.count == cleaner.maximumEntries)
        #expect(limited.last?.content.contains("Entry 6: Text 6.") == true)
        #expect(cleaner.cleaned(raw, requestedCount: 5).count == 5)
        #expect(cleaner.cleaned(raw, requestedCount: 2).count == cleaner.maximumEntries)
    }

    @Test("Overflow that would not fit in the last entry is left out")
    func overflowRespectsContentLimit() {
        let long = String(repeating: "word ", count: 250)
        let result = cleaner.cleaned([entry("A", long), entry("B", long), entry("C", long), entry("D", long)])
        #expect(result.count == 3)
        #expect(result.allSatisfy { $0.content.count <= cleaner.maximumContentCharacters })
    }

    @Test("The number of entries the game master asked for", arguments: [
        ("Create three NPCs who live around the old lighthouse.", 3),
        ("gimme 3 rumors about the mine", 3),
        ("Erfinde vier Gerüchte über den Friedhof.", 4),
        ("Gib mir fünf Namen", 5),
        ("Give me a few names.", nil),
        ("Describe the arrival in the city.", nil)
    ] as [(String, Int?)])
    func requestedCount(_ request: String, _ expected: Int?) {
        #expect(GeneratedEntryCleaner.requestedCount(in: request, materialStart: "<material>") == expected)
    }

    @Test("A number inside the refined material is no request")
    func materialIsNoRequest() {
        let request = "Refine and expand the entry.\n<material>\nRoom 3: three rats\n</material>"
        #expect(GeneratedEntryCleaner.requestedCount(in: request, materialStart: "<material>") == nil)
    }

    @Test("The cleaned beginning of a list keeps its titles and order when the list grows")
    func cleaningIsPrefixStable() {
        let raw = [
            entry("1. A", "Text a."),
            entry("", "No title."),
            entry("**A**", "Repeat."),
            entry("Hooks: what if", "Idea."),
            entry("Sentence title that is far too long to be scanned quickly: and a rest", "Text d."),
            entry("E", "Text e."),
            entry("F", "Text f."),
            entry("G", "Text g.")
        ]
        let full = cleaner.cleaned(raw)
        for count in 0...raw.count {
            let prefix = cleaner.cleaned(Array(raw.prefix(count)))
            #expect(prefix.count <= full.count)
            #expect(full.prefix(prefix.count).map(\.title) == prefix.map(\.title))
        }
    }
}

@Suite("Sheet index line")
struct SheetIndexLineTests {
    @Test("An entry is listed with the first sentence of its text")
    func firstSentence() {
        let line = SheetIndexLine.line(name: " Old mill ", content: "Abandoned for years. Lights flicker at night.")
        #expect(line == "- Old mill: Abandoned for years.")
    }

    @Test("A long first sentence is cut")
    func longSentence() {
        let content = String(repeating: "word ", count: 60)
        let snippet = SheetIndexLine.snippet(of: content)
        #expect(snippet.count <= SheetIndexLine.maximumSnippetCharacters + 1)
        #expect(snippet.hasSuffix("…"))
    }

    @Test("An entry without text is listed by its title, one without a title is left out")
    func edgeCases() {
        #expect(SheetIndexLine.line(name: "Cellar", content: "  ") == "- Cellar")
        #expect(SheetIndexLine.line(name: "  ", content: "Text.") == nil)
    }

    @Test("Line breaks in the text do not break the list")
    func lineBreaks() {
        #expect(SheetIndexLine.line(name: "Gate", content: "Iron\ndoor without a latch")?.contains("\n") == false)
    }
}

#endif

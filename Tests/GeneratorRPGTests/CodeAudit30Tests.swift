// @copyright André Trettin

#if !os(tvOS) && canImport(Testing)
import CoreRPG
import Foundation
import Testing

@testable import GeneratorRPG

// MARK: - §5 Bugs

/// CODE_AUDIT_30 §5.42: every analyzer stores its tags through the same code-enforced rules,
/// not only the PDF analyzer: no tag that repeats the title, no generic tag, no banned word.
@Suite("Code audit 30 – generated tag rules")
struct CodeAudit30TagRuleTests {
    private let modelTags = ["Rollenspiel", "Dark Setting", "Crypt", "Bones", "Undead", "Ghouls"]

    private func expectRulesHold(_ tags: [String], title: String = "Crypt", sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(!tags.contains("Rollenspiel"), "generic tag kept: \(tags)", sourceLocation: sourceLocation)
        #expect(!tags.contains("Dark Setting"), "banned word kept: \(tags)", sourceLocation: sourceLocation)
        #expect(!tags.contains(title), "title kept: \(tags)", sourceLocation: sourceLocation)
        #expect(tags.contains("Bones"), sourceLocation: sourceLocation)
    }

    @Test("Map tags")
    func mapTags() {
        expectRulesHold(MapSummaryGeneration.tags(kind: nil, contentTags: modelTags, title: "Crypt", outputLanguage: "en"))
    }

    @Test("Adventure tags")
    func adventureTags() {
        expectRulesHold(AdventureSummaryGeneration.tags(facts: AdventurePartyFacts(text: ""), kind: nil, contentTags: modelTags, title: "Crypt", outputLanguage: "en"))
    }

    @Test("Character tags")
    func characterTags() {
        let tags = CharacterSummaryAnalysis.tags(race: "Rollenspiel", occupation: "Bones", traits: ["Dark Setting", "Undead"], playerName: nil)
        #expect(tags == ["Bones", "Undead"])
    }

    @Test("Table tags")
    func tableTags() {
        expectRulesHold(TableSummaryAnalyzer.storedTags(modelTags, title: "Crypt"))
    }

    @Test("Photo tags")
    func photoTags() {
        expectRulesHold(PhotoSummaryAnalyzer.storedTags(modelTags, title: "Crypt"))
    }

    @Test("The Human fallback race is written in the output language (§5.47)")
    func humanFallbackIsLocalized() {
        #expect(CharacterSummaryGeneration.verifiedRace("Magierin", in: "", outputLanguage: "French") == "Humain")
        #expect(CharacterSummaryGeneration.verifiedRace("Magierin", in: "", outputLanguage: "German") == "Mensch")
        #expect(CharacterSummaryGeneration.verifiedRace("Magierin", in: "", outputLanguage: "English") == "Human")
    }
}

#endif

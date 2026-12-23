//
//  GeneratorRPGTests.swift
//  GeneratorRPGTests
//
//  Created by Andre Trettin on 2/10/2568 BE.
//

import Testing
@testable import GeneratorRPG

@MainActor
struct GeneratorRPGTests {

    @Test func limitedTextAddsMarkerWithinBudget() {
        let result = FoundationModelInputLimiter.limitedText(
            "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ",
            maxCharacters: 32
        )

        #expect(result.count == 32)
        #expect(result.hasSuffix(FoundationModelInputLimiter.truncationMarker))
    }

    @Test func limitedTextShrinksTheBudgetForTokenDenseScripts() {
        let latin = String(repeating: "a", count: 4_000)
        let japanese = String(repeating: "魔", count: 4_000)

        let latinResult = FoundationModelInputLimiter.limitedText(latin, maxCharacters: 3_000)
        let japaneseResult = FoundationModelInputLimiter.limitedText(japanese, maxCharacters: 3_000)

        #expect(latinResult.count == 3_000, "Latin text keeps the full character budget")
        #expect(japaneseResult.count == 1_000, "one token per character: a third of the budget")
        #expect(japaneseResult.hasSuffix(FoundationModelInputLimiter.truncationMarker))
    }

    @Test func combinedTextShrinksTheBudgetForTokenDenseScripts() {
        let result = FoundationModelInputLimiter.limitedCombinedText(
            pages: [(pageNumber: 1, text: String(repeating: "魔", count: 4_000))],
            maxPages: 5,
            maxCharacters: 3_000
        )

        #expect(result.count == 1_000)
    }

    @Test func combinedTextHonorsPageAndCharacterLimits() {
        let result = FoundationModelInputLimiter.limitedCombinedText(
            pages: ["first", "second", "third"],
            maxPages: 2,
            maxCharacters: 1_000
        )

        #expect(result.contains("--- Page 1 ---"))
        #expect(result.contains("--- Page 2 ---"))
        #expect(!result.contains("--- Page 3 ---"))
        #expect(result.contains("first"))
        #expect(result.contains("second"))
    }

    /// The window is the model's own, not a fixed 4,096, and a request leaves room for its answer and overhead.
    @Test func characterBudgetLeavesRoomForTheAnswer() {
        let window = FoundationModelInputLimiter.contextWindowTokens
        #expect(window >= 4_096)

        let characters = FoundationModelInputLimiter.characterBudget(responseTokens: 1_200, overheadTokens: 800, maximum: .max)
        #expect(characters == (window - 2_000) * FoundationModelInputLimiter.charactersPerToken)
        #expect(FoundationModelInputLimiter.characterBudget(responseTokens: 1_200, overheadTokens: 800, maximum: 100) == 100)
        #expect(FoundationModelInputLimiter.characterBudget(responseTokens: window, overheadTokens: 800, maximum: 100) == 1)
    }

    @Test func adjustedPrefixAndSuffixCountDenseScripts() {
        let latin = String(repeating: "a", count: 200) + "z"
        let japanese = String(repeating: "魔", count: 200)

        #expect(FoundationModelInputLimiter.adjustedPrefix(latin, maxCharacters: 90).count == 90)
        #expect(FoundationModelInputLimiter.adjustedPrefix(japanese, maxCharacters: 90).count == 30)
        #expect(FoundationModelInputLimiter.adjustedSuffix(latin, maxCharacters: 3).hasSuffix("az"))
        #expect(FoundationModelInputLimiter.adjustedSuffix(japanese, maxCharacters: 90).count == 30)
        #expect(FoundationModelInputLimiter.adjustedPrefix(latin, maxCharacters: 0).isEmpty)
    }

}

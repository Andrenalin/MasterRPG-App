// @copyright André Trettin

import Foundation
import FoundationModels

struct FoundationModelInputLimiter {
    struct PageText: Equatable, Sendable {
        let pageNumber: Int
        let text: String
        let wasTruncated: Bool
    }

    static let truncationMarker = "\n[Content truncated...]"

    /// The one characters-per-token estimate for Latin text, shared by every budget below.
    static let charactersPerToken = 3
    /// The on-device model's context window (input, instructions, schema and output together), as the model of this
    /// system reports it; 4,096, the smallest one, when it reports none.
    static var contextWindowTokens: Int {
        let size = SystemLanguageModel.default.contextSize
        return size > 0 ? size : 4_096
    }

    /// The characters of Latin text that fit a request beside an answer of `responseTokens` and `overheadTokens` of
    /// instructions, schema and framing, at most `maximum`.
    static func characterBudget(responseTokens: Int, overheadTokens: Int, maximum: Int) -> Int {
        min(maximum, max(1, (contextWindowTokens - responseTokens - overheadTokens) * charactersPerToken))
    }

    /// The beginning of `text` that fits `maxCharacters` of Latin text: fewer characters of a dense script. Unlike
    /// `limitedText` without a marker, for text the model writes entries or answers from.
    static func adjustedPrefix(_ text: String, maxCharacters: Int) -> String {
        guard maxCharacters > 0 else { return "" }
        return String(text.prefix(scriptAdjustedLimit(for: text, maxCharacters: maxCharacters)))
    }

    /// The same for the end of `text`.
    static func adjustedSuffix(_ text: String, maxCharacters: Int) -> String {
        guard maxCharacters > 0 else { return "" }
        return String(text.suffix(scriptAdjustedLimit(for: text.suffix(sampleLength), maxCharacters: maxCharacters)))
    }

    /// The characters of one page an extraction can send when the model writes the page back
    /// as structured blocks: the page costs its tokens twice (in the prompt and in the answer),
    /// next to the instructions, schema and framing (`overheadTokens`). A page that does not
    /// fit overflows the context and is skipped. See CODE_AUDIT_28 §7.13.
    static func reproducedPageCharacterBudget(overheadTokens: Int) -> Int {
        max(1, (contextWindowTokens - overheadTokens) / 2 * charactersPerToken)
    }

    /// What the answer may use once the prompt of `inputCharacters` is in: the rest of the window.
    static func responseTokenBudget(inputCharacters: Int, overheadTokens: Int) -> Int {
        let inputTokens = (inputCharacters + charactersPerToken - 1) / charactersPerToken
        return max(256, contextWindowTokens - overheadTokens - inputTokens)
    }

    /// `maxCharacters` is a budget for Latin text (about three characters per token). Chinese,
    /// Japanese and Korean text costs about one token per character, so the same character count
    /// would overflow the model's context window and the whole analysis would fail; the budget
    /// shrinks with the share of such characters. See CODE_AUDIT §5.20.
    static func scriptAdjustedLimit(for text: some StringProtocol, maxCharacters: Int) -> Int {
        let sample = text.prefix(sampleLength)
        guard !sample.isEmpty else { return maxCharacters }
        let dense = sample.unicodeScalars.count(where: isTokenDense)
        let fraction = Double(dense) / Double(sample.unicodeScalars.count)
        let factor = 1 - fraction * (2.0 / 3.0)
        return max(1, Int((Double(maxCharacters) * factor).rounded(.down)))
    }

    private static let sampleLength = 2_000

    private static func isTokenDense(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3040...0x30FF,   // Hiragana, Katakana
             0x3400...0x4DBF,   // CJK Extension A
             0x4E00...0x9FFF,   // CJK Unified Ideographs
             0xAC00...0xD7AF,   // Hangul syllables
             0xF900...0xFAFF,   // CJK Compatibility Ideographs
             0x20000...0x2A6DF: // CJK Extension B
            true
        default:
            false
        }
    }

    static func limitedText(_ text: String, maxCharacters: Int) -> String {
        cut(text, maxCharacters: scriptAdjustedLimit(for: text, maxCharacters: maxCharacters))
    }

    private static func cut(_ text: String, maxCharacters: Int) -> String {
        guard maxCharacters > 0 else { return "" }
        guard text.count > maxCharacters else { return text }

        let marker = Self.truncationMarker
        guard maxCharacters > marker.count else {
            return String(marker.prefix(maxCharacters))
        }

        let contentLimit = max(0, maxCharacters - marker.count)
        return String(text.prefix(contentLimit)) + marker
    }

    static func limitedCombinedText(
        pages: [String],
        maxPages: Int,
        maxCharacters: Int
    ) -> String {
        limitedCombinedText(
            pages: pages.enumerated().map { (pageNumber: $0.offset + 1, text: $0.element) },
            maxPages: maxPages,
            maxCharacters: maxCharacters
        )
    }

    /// The same for pages that carry their own number. A document's empty pages are dropped
    /// before this, so the position in the list is not the page number: labelling by position
    /// told the model that page 7 was page 3 and made every section's page number wrong.
    /// See CODE_AUDIT_22 §5.8.
    static func limitedCombinedText(
        pages: [(pageNumber: Int, text: String)],
        maxPages: Int,
        maxCharacters: Int
    ) -> String {
        guard maxPages > 0, maxCharacters > 0 else { return "" }

        let maxCharacters = scriptAdjustedLimit(
            for: pages.prefix(maxPages).map { $0.text }.joined(separator: "\n"),
            maxCharacters: maxCharacters
        )
        var combined = ""
        for (pageNumber, pageText) in pages.prefix(maxPages) where !pageText.isEmpty {
            let pageBlock = "--- Page \(pageNumber) ---\n\(UntrustedPromptText.pageText(pageText))\n\n"
            if combined.count + pageBlock.count > maxCharacters {
                let remaining = maxCharacters - combined.count
                if remaining > 0 {
                    combined += cut(pageBlock, maxCharacters: remaining)
                } else if !combined.hasSuffix(truncationMarker) {
                    combined += truncationMarker
                }
                break
            }
            combined += pageBlock
        }

        return combined
    }
}

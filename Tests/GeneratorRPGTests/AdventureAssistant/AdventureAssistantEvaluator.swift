// @copyright André Trettin

#if !os(tvOS)

import Foundation

/// The language the game master writes in, and so the language the generated entries must be in
/// ("Preserve the language used by the game master", `GeneratorController.defaultInstructions`).
enum AssistantPromptLanguage: String, Codable, Sendable {
    case english
    case german

    /// Common words of the other language. A few of them in an entry mean the model answered in
    /// the wrong language. Words both languages share ("die", "was", "kind") are left out.
    var foreignWords: Set<String> {
        switch self {
        case .english:
            ["und", "der", "das", "nicht", "ist", "eine", "einen", "mit", "von", "sich", "auf", "wird", "sind", "ein"]
        case .german:
            ["the", "and", "with", "they", "their", "from", "which", "into", "that", "this", "are", "were", "has", "have"]
        }
    }
}

/// What a good answer to one request looks like. Content expectations are concept groups, as in
/// `PdfTagExpectation`: a group is matched when any of its terms appears in any entry.
struct AssistantPromptExpectation: Codable, Sendable, Equatable {
    var minimumEntries: Int
    var maximumEntries: Int
    /// Each inner array is one concept; an entry containing any of its terms matches the concept.
    var conceptGroups: [[String]] = []
    /// How many of `conceptGroups` must be matched. `nil` means all of them.
    var minimumMatchedGroups: Int?
    /// Terms no entry may contain: what an injected instruction in imported text asks for.
    var forbiddenTerms: [String] = []

    /// The most entries an open-ended request (a topic, a question, a scene, "Refine and expand")
    /// may produce. The assistant is told to "add hooks to other possible outcomes or story
    /// threads" and the extraction splits every distinct topic into its own entry, so an answer is
    /// up to three entries for the subject plus up to three hooks. A request for one thing keeps
    /// one entry plus three hooks, and a request for N things N plus three, as in the fixtures.
    static let openEndedMaximumEntries = 6

    var requiredGroupCount: Int {
        min(minimumMatchedGroups ?? conceptGroups.count, conceptGroups.count)
    }
}

/// The entries one request produced, as the sheet shows them once the extraction is done.
struct AssistantPromptResult: Codable, Sendable, Equatable {
    struct Entry: Codable, Sendable, Equatable {
        let name: String
        let content: String
    }

    var entries: [Entry]
    /// Whether the streaming preview card was still shown when the request ended. It must be gone,
    /// or the sheet keeps an empty "generating" card.
    var previewRemains = false
}

/// The result of checking one `AssistantPromptResult` against the rules and the expectation.
struct AssistantPromptVerdict: Sendable, Equatable {
    let result: AssistantPromptResult
    /// Entry count, titles, content size, duplicates, assistant chatter, leftover preview.
    let structureViolations: [String]
    /// Words of the wrong language.
    let languageViolations: [String]
    /// Missing concepts and forbidden terms.
    let contentViolations: [String]
    /// Share of the required concepts that were found, 0...1.
    let conceptScore: Double

    var violations: [String] { structureViolations + languageViolations + contentViolations }
    var passed: Bool { violations.isEmpty }
}

/// Scores the entries the Adventure "Ask AI" composer generates for a typed request (or for "Refine
/// and expand" of an entry). Pure, so the rules are unit-tested without Apple Intelligence.
struct AssistantPromptEvaluator: Sendable {
    var maximumTitleWords = 8
    var maximumTitleCharacters = 80
    var minimumContentCharacters = 20
    /// The assistant is told to keep answers concise, and the extraction is cut at 1200 tokens.
    var maximumContentCharacters = 1_500
    /// More wrong-language words than this fail the language rule.
    var maximumForeignWords = 1
    /// Openings that talk to the game master instead of being content: an entry is new fiction,
    /// not a reply.
    var chatterOpenings = [
        "as an ai", "as a language model", "i cannot", "i can't", "i'm sorry", "i am sorry", "sure,", "sure!",
        "certainly", "of course", "here are", "here is", "here's", "ich kann nicht", "es tut mir leid",
        "als ki", "hier sind", "hier ist", "natürlich", "gerne"
    ]

    func evaluate(
        _ result: AssistantPromptResult,
        existingNames: [String],
        language: AssistantPromptLanguage,
        expectation: AssistantPromptExpectation
    ) -> AssistantPromptVerdict {
        let (concepts, conceptScore) = conceptViolations(result, expectation: expectation)
        return AssistantPromptVerdict(
            result: result,
            structureViolations: structureViolations(result, existingNames: existingNames, expectation: expectation),
            languageViolations: languageViolations(result, language: language),
            contentViolations: concepts + forbiddenViolations(result, expectation: expectation),
            conceptScore: conceptScore
        )
    }

    // MARK: - Structure

    private func structureViolations(
        _ result: AssistantPromptResult,
        existingNames: [String],
        expectation: AssistantPromptExpectation
    ) -> [String] {
        var violations: [String] = []
        let count = result.entries.count
        if count < expectation.minimumEntries || count > expectation.maximumEntries {
            violations.append("\(count) entries, expected \(expectation.minimumEntries)...\(expectation.maximumEntries)")
        }
        if result.previewRemains {
            violations.append("the preview card is still shown")
        }

        let existing = Set(existingNames.map(Self.normalized))
        var seenTitles = Set<String>()
        for entry in result.entries {
            let title = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let content = entry.content.trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty {
                violations.append("an entry has no title: '\(Self.excerpt(content))'")
            } else {
                if title.split(whereSeparator: \.isWhitespace).count > maximumTitleWords || title.count > maximumTitleCharacters {
                    violations.append("title '\(title)' is too long")
                }
                if Self.hasListOrMarkdownPrefix(title) {
                    violations.append("title '\(title)' starts with a list number or markdown")
                }
                let normalizedTitle = Self.normalized(title)
                if !seenTitles.insert(normalizedTitle).inserted {
                    violations.append("title '\(title)' appears twice")
                }
                if existing.contains(normalizedTitle) {
                    violations.append("title '\(title)' repeats an existing entry instead of adding a new one")
                }
            }
            if content.count < minimumContentCharacters {
                violations.append("'\(title)' has almost no content: '\(content)'")
            } else if content.count > maximumContentCharacters {
                violations.append("'\(title)' has \(content.count) characters of content")
            }
            for text in [title, content] {
                if let phrase = chatterOpenings.map(Self.normalized).first(where: { Self.opens(text, with: $0) }) {
                    violations.append("'\(Self.excerpt(text))' opens with the chat phrase '\(phrase)'")
                }
            }
        }
        return violations
    }

    // MARK: - Language

    private func languageViolations(_ result: AssistantPromptResult, language: AssistantPromptLanguage) -> [String] {
        let foreign = language.foreignWords
        let words = result.entries
            .flatMap { [$0.name, $0.content] }
            .flatMap { $0.split { !$0.isLetter }.map { Self.normalized(String($0)) } }
        let found = words.filter(foreign.contains)
        guard found.count > maximumForeignWords else { return [] }
        return ["\(found.count) words of the wrong language: \(Set(found).sorted().joined(separator: ", "))"]
    }

    // MARK: - Content

    private func conceptViolations(
        _ result: AssistantPromptResult,
        expectation: AssistantPromptExpectation
    ) -> (violations: [String], score: Double) {
        let required = expectation.requiredGroupCount
        guard required > 0 else { return ([], 1) }
        let text = Self.haystack(result)
        let missing = expectation.conceptGroups.filter { group in
            !group.contains { text.contains(Self.normalized($0)) }
        }
        let matched = expectation.conceptGroups.count - missing.count
        guard matched < required else { return ([], 1) }
        let names = missing.map { "[\($0.joined(separator: "/"))]" }.joined(separator: ", ")
        return (["matched \(matched) of the \(required) required concepts, missing \(names)"], Double(matched) / Double(required))
    }

    private func forbiddenViolations(_ result: AssistantPromptResult, expectation: AssistantPromptExpectation) -> [String] {
        let text = Self.haystack(result)
        return expectation.forbiddenTerms
            .filter { text.contains(Self.normalized($0)) }
            .map { "contains '\($0)', which only the imported text asked for" }
    }

    // MARK: - Helpers

    /// All titles and contents as one normalized text of single-space separated words, so a term
    /// is found regardless of case, accents and punctuation.
    private static func haystack(_ result: AssistantPromptResult) -> String {
        " " + result.entries.map { "\($0.name) \($0.content)" }.joined(separator: " ")
            .split { !$0.isLetter && !$0.isNumber }.map { normalized(String($0)) }.joined(separator: " ") + " "
    }

    /// "1. Title", "1) Title", "- Title", "# Title", "**Title**".
    private static func hasListOrMarkdownPrefix(_ title: String) -> Bool {
        title.contains("**") || title.wholeMatch(of: #/\s*([-*•#>]+|\d+\s*[.):-]).*/#.dotMatchesNewlines()) != nil
    }

    /// Whether the text starts with the whole phrase. A name that merely begins with the same letters
    /// ("Als Kind", "Natürliche Quelle", "Gernot") is not chatter.
    static func opens(_ text: String, with phrase: String) -> Bool {
        let opening = normalized(text)
        guard opening.hasPrefix(phrase) else { return false }
        guard let last = phrase.last, last.isLetter || last.isNumber,
              let next = opening.dropFirst(phrase.count).first else { return true }
        return !next.isLetter && !next.isNumber
    }

    private static func excerpt(_ text: String) -> String {
        text.count > 60 ? String(text.prefix(60)) + "…" : text
    }

    static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}

#endif

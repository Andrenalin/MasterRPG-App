// @copyright André Trettin

import Foundation
import FoundationModels

/// Analyzes table entry text and extracts structured metadata using on-device AI.
struct TableSummaryAnalyzer: Sendable {

    static func storedTags(_ tags: [String], title: String) -> [String] {
        // The code-enforced rules of every generated tag list. See CODE_AUDIT_30 §5.42.
        GeneratedTagRules.cleaned(tags, title: title)
    }

    private let maxCharacters: Int
    private let instructions: String

    init(maxCharacters: Int = 7000, instructions: String? = nil) {
        self.maxCharacters = maxCharacters
        self.instructions = instructions ?? Self.defaultInstructions
    }

    func analyze(entriesText: String, resultModel: TableSummaryAnalyzerResultModel, outputLanguage: String = "English") async throws -> TableSummaryAnalysis {
        try AnalyzerRunner.requireModel()

        let truncated = FoundationModelInputLimiter.limitedText(entriesText, maxCharacters: maxCharacters)

        let activeInstructions = instructions + "\nIMPORTANT: All output must be written in \(outputLanguage), regardless of the input language.\n" + UntrustedPromptText.instruction
        let session = LanguageModelSession(instructions: activeInstructions)
        session.prewarm()

        let stream = session.streamResponse(
            to: buildPrompt(with: truncated, outputLanguage: outputLanguage),
            generating: TableSummaryAnalysis.self
        )

        var latestContent: TableSummaryAnalysis.PartiallyGenerated?

        try await AnalyzerRunner.run(subject: .table) {
            for try await snapshot in stream {
                let content = snapshot.content
                latestContent = content
                let progress = TableSummaryAnalysisProgress(content)
                await resultModel.setAnalysisProgress(progress)
            }
        }

        guard let partial = latestContent,
              let title = partial.title,
              let description = partial.description,
              let tags = partial.tags else {
            throw PdfSummaryAnalysisError.generationFailed(
                String(
                    localized: "Streaming completed but no content was received.",
                    bundle: .module
                )
            )
        }

        return TableSummaryAnalysis(title: title, description: description, tags: Self.storedTags(tags, title: title))
    }

    private func buildPrompt(with text: String, outputLanguage: String) -> String {
        """
        Analyze these RPG table entries and extract structured metadata.
        Output language: \(outputLanguage)

        Table entries:
        \(UntrustedPromptText.fenced(text))

        Provide in \(outputLanguage):
        - A title of 2 to 6 words that names what the entries are about
        - A description of one or two sentences: what the entries contain and what the table is used for
        - \(GeneratedTagRules.countText) specific tags: what kind of table it is, what the entries are about, and their specific places, creatures, items, factions or themes
        """
    }


    private static let defaultInstructions = """
    Analyze RPG table entries (random tables, encounter tables, loot tables, etc.).
    Extract a title, a description and tags.
    The title has 2 to 6 words and names what the entries are about. It is no sentence, has no \
    final period and no label before it ("Table: Forest Encounters"), and is never just "Table" \
    or "Random Table".
    The description has one or two sentences: what the entries contain and what the table is \
    used for. It does not repeat the title.
    Tags are \(GeneratedTagRules.countText) short keywords that tell this table apart from other tables: \
    what kind of table it is (rumors, encounters, loot ...), what the entries are about, and \
    their specific places, creatures, items, factions and themes. \(GeneratedTagRules.rules(extraGenericTags: TableSummaryAnalysis.genericTags))
    Never use the words \(GeneratedTagRules.bannedWordsText) in the description either.
    Be precise and factual.
    """
}

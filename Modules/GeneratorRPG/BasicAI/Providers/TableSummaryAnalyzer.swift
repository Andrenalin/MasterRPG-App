// @copyright André Trettin

import CoreRPG
import Foundation
import FoundationModels
import os.log

/// Analyzes table entry text and extracts structured metadata using on-device AI.
struct TableSummaryAnalyzer: Sendable {

    static func storedTags(_ tags: [String], title: String) -> [String] {
        // The code-enforced rules of every generated tag list. See CODE_AUDIT_30 §5.42.
        GeneratedTagRules.cleaned(tags, title: title)
    }

    /// A low temperature: at the default the same table got "Treasure Hoard" in one run and a
    /// description of "valuable objects" without any treasure word in the next. Low, not greedy, so
    /// analyzing again can still give another wording.
    static let generationOptions = GenerationOptions(temperature: 0.3)

    /// How many of the model's own tags stay in front of the use context: its first tags say what
    /// kind of table it is and what the entries are about, the later ones list entry details.
    static let leadingGeneratedTagCount = 2

    /// The model's first `leadingGeneratedTagCount` tags, then the use context (purpose, place,
    /// genre), then the model's remaining tags, cleaned and capped by `storedTags(_:title:)`. A tag
    /// of the model with more words than `GeneratedTagRules.maximumWordsPerTag` goes too: the rules
    /// allow three, but the model sometimes lists all places of the entries in one tag. Without a
    /// context the model's tags are kept otherwise as they are.
    static func storedTags(_ tags: [String], context: TableUseContext?, title: String, outputLanguage: String) -> [String] {
        let generated = storedTags(
            tags.filter { $0.split(whereSeparator: \.isWhitespace).count <= GeneratedTagRules.maximumWordsPerTag },
            title: title
        )
        guard let context else {
            return generated
        }
        let merged = generated.prefix(leadingGeneratedTagCount)
            + context.tagCandidates(outputLanguage: outputLanguage)
            + generated.dropFirst(leadingGeneratedTagCount)
        return storedTags(Array(merged), title: title)
    }

    private let maxCharacters: Int
    private let instructions: String

    init(maxCharacters: Int = 7000, instructions: String? = nil) {
        self.maxCharacters = maxCharacters
        self.instructions = instructions ?? Self.defaultInstructions
    }

    func analyze(entriesText: String, resultModel: TableSummaryAnalyzerResultModel, outputLanguage: String = "English") async throws -> TableSummaryAnalysis {
        try AnalyzerRunner.requireModel(outputLanguage: outputLanguage, subject: .table)

        let truncated = FoundationModelInputLimiter.limitedText(entriesText, maxCharacters: maxCharacters)

        let activeInstructions = instructions + "\nIMPORTANT: All output must be written in \(outputLanguage), regardless of the input language.\n" + UntrustedPromptText.instruction

        // A fresh session per run, so the guardrail retry the PDF analyzer has works here too.
        // See CODE_AUDIT_31 §5.50.
        let latestContent = try await AnalyzerRunner.run(subject: .table, retriesGuardrailOnce: true) {
            // Numbers and short words take more tokens than the estimate: once more with less of a dense table.
            try await AnalyzerRunner.retryingWithLessInput(characters: maxCharacters) { characters in
                let input = FoundationModelInputLimiter.limitedText(entriesText, maxCharacters: characters)
                return try await AnalyzerRunner.streamed(
                    instructions: activeInstructions,
                    prompt: buildPrompt(with: input, outputLanguage: outputLanguage),
                    generating: TableSummaryAnalysis.self,
                    options: Self.generationOptions
                ) { content in
                    await resultModel.setAnalysisProgress(TableSummaryAnalysisProgress(content))
                }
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

        let context = try await useContext(entriesText: truncated, outputLanguage: outputLanguage)
        return TableSummaryAnalysis(
            title: title,
            description: description,
            tags: Self.storedTags(tags, context: context, title: title, outputLanguage: outputLanguage)
        )
    }

    /// Asks where and why the table is used (`TableUseContext`) in a fresh session with only the
    /// untrusted-text instruction. Measured on a table about smugglers and illegal implants: as a
    /// follow-up in the main session, or with instructions of its own ("You tell how a game master
    /// uses an RPG table …"), the model refused every time; asking "what is it rolled for and where
    /// is it used" without the genre, or ending the prompt with "Translate words from the entries
    /// into English.", hit the guardrail every time. This wording answered every time. `nil`
    /// when the model fails or declines: the tags of the main generation are good enough without
    /// it, so a failure here never fails the analysis. Only a cancellation is thrown.
    private func useContext(entriesText: String, outputLanguage: String) async throws -> TableUseContext? {
        let session = LanguageModelSession(instructions: UntrustedPromptText.instruction)
        let prompt = """
        \(UntrustedPromptText.fenced(entriesText))

        Answer in \(outputLanguage) and translate words from the entries. In \(outputLanguage), in \
        one or two words each: what situation in play is the table rolled for, in what kind of \
        landscape or place is it used (infer it from the entries when they do not name it), and \
        what is the genre of the entries?
        """
        do {
            let context = try await session.respond(
                to: prompt, generating: TableUseContext.self, options: Self.generationOptions
            ).content
            Logger.generatorRPG.debug("Table use context: \(context.purpose, privacy: .private) | \(context.place, privacy: .private) | \(context.genre.rawValue, privacy: .public)")
            return context
        } catch {
            try Task.checkCancellation()
            Logger.generatorRPG.notice("Table use context failed, keeping the generated tags: \(error.localizedDescription, privacy: .private)")
            return nil
        }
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

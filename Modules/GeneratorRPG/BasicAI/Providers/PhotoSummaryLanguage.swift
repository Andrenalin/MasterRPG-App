// @copyright André Trettin

#if !os(tvOS)

import Foundation
import FoundationModels
import NaturalLanguage

/// Makes sure the analysis of a photo is written in the language that was asked for.
///
/// The on-device model answers a picture in English now and then, whatever the prompt says (a title, or the whole entry).
/// The check is made in code, on the text that came back, and a second text-only pass translates what is in the wrong
/// language: the description first, then the title and the tags from that description, since a translation of the tag line
/// alone keeps most of the words as they are.
enum PhotoSummaryLanguage {

    /// The code of the language the prompts call `englishName` ("German" is "de"); `nil` for a name that is not offered.
    static func code(forEnglishName englishName: String) -> String? {
        OutputLanguage.supported.first { $0.englishName == englishName }?.id
    }

    /// `false` only when `text` is clearly written in another language than `code`: a text with too few words to tell,
    /// or one that mixes languages, passes.
    static func isWritten(_ text: String, in code: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 5)
        let target = hypotheses[NLLanguage(rawValue: code)] ?? 0
        let strongest = hypotheses.values.max() ?? 0
        return target >= 0.25 || strongest < 0.6
    }

    /// Whether the title and tags are written in the language, judged together as one text.
    static func areTitleAndTagsWritten(_ analysis: PhotoSummaryAnalysis, in code: String) -> Bool {
        isWritten(([analysis.title] + analysis.tags).joined(separator: ", "), in: code)
    }

    /// `analysis` in the language `outputLanguage` (the English name of it). It is the same analysis when its text is in
    /// that language already, when the language is not one the app offers, or when the on-device model cannot translate it.
    @available(anyAppleOS 27.0, *)
    static func conformed(_ analysis: PhotoSummaryAnalysis, to outputLanguage: String) async -> PhotoSummaryAnalysis {
        guard let code = code(forEnglishName: outputLanguage), SystemLanguageModel.default.availability == .available else {
            return analysis
        }
        let summaryIsRight = isWritten(analysis.summary, in: code)
        let restIsRight = areTitleAndTagsWritten(analysis, in: code)
        guard !summaryIsRight || !restIsRight else { return analysis }
        do {
            var summary = analysis.summary
            if !summaryIsRight {
                summary = try await translatedSummary(analysis.summary, to: outputLanguage)
                try Task.checkCancellation()
            }
            let written = try await titleAndTags(for: analysis, summary: summary, in: outputLanguage)
            return PhotoSummaryAnalysis(
                title: written.title,
                summary: summary,
                tags: PhotoSummaryAnalyzer.storedTags(written.tags, title: written.title)
            )
        } catch {
            return analysis
        }
    }

    // MARK: - Prompts

    static func summaryPrompt(_ summary: String, language: String) -> String {
        """
        Translate this description of a picture into \(language). Answer with the translation only.

        \(summary)
        """
    }

    static func titleAndTagsPrompt(title: String, tags: [String], summary: String, language: String) -> String {
        """
        Here are a title, a description and tags of a picture. The description is written in \(language); the title and the \
        tags may be in another language. Write the title and every tag in \(language), with the words of the description \
        where you can. The title has 2 to 5 words. Keep the number of tags. Answer in exactly two lines:
        Title: <the title in \(language)>
        Tags: <the tags in \(language), separated by commas>

        Title: \(title)
        Description: \(summary)
        Tags: \(tags.joined(separator: ", "))
        """
    }

    // MARK: - Private

    private static func translatedSummary(_ summary: String, to language: String) async throws -> String {
        let session = LanguageModelSession(
            model: SystemLanguageModel(guardrails: .permissiveContentTransformations),
            instructions: "You translate descriptions of fantasy artwork. Keep the meaning and add nothing."
        )
        let response = try await session.respond(to: summaryPrompt(summary, language: language))
        let translated = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
        // An answer that is empty or far longer than the text is no translation.
        guard !translated.isEmpty, translated.count <= summary.count * 3 else { throw PhotoSummaryAnalysisError.declinedByModel }
        return translated
    }

    private static func titleAndTags(
        for analysis: PhotoSummaryAnalysis, summary: String, in language: String
    ) async throws -> (title: String, tags: [String]) {
        let session = LanguageModelSession(
            model: SystemLanguageModel(guardrails: .permissiveContentTransformations),
            instructions: "You write catalogue entries for fantasy artwork. Every word of your answer is written in \(language)."
        )
        let response = try await session.respond(
            to: titleAndTagsPrompt(title: analysis.title, tags: analysis.tags, summary: summary, language: language)
        )
        // The reader of the photo answer wants a description too: the two lines are read with the one that is known.
        guard let read = PhotoSummaryTextFormat.analysis(from: response.content + "\nDescription: " + summary) else {
            throw PhotoSummaryAnalysisError.declinedByModel
        }
        return (read.title.isEmpty ? analysis.title : read.title, read.tags)
    }
}

#endif

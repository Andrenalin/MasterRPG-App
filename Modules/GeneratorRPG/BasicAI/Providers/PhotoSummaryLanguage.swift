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
    static func conformed(_ analysis: PhotoSummaryAnalysis, to outputLanguage: String) async throws -> PhotoSummaryAnalysis {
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
        } catch let error as CancellationError {
            throw error
        } catch {
            return analysis
        }
    }

    /// The kinds of picture the instructions name as examples. The model copies one of them as the
    /// first tag now and then, in a German answer too, where one English word among German ones
    /// passes `areTitleAndTagsWritten`.
    private static let kindWords: [String: [String]] = [
        "portrait": ["Porträt", "Portrait", "Retrato", "Ritratto", "Retrato", "Portret", "Portret", "肖像"],
        "character": ["Charakter", "Personnage", "Personaje", "Personaggio", "Personagem", "Personage", "Postać", "キャラクター"],
        "landscape": ["Landschaft", "Paysage", "Paisaje", "Paesaggio", "Paisagem", "Landschap", "Krajobraz", "風景"],
        "map": ["Karte", "Carte", "Mapa", "Mappa", "Mapa", "Kaart", "Mapa", "地図"],
        "creature": ["Kreatur", "Créature", "Criatura", "Creatura", "Criatura", "Wezen", "Stworzenie", "生き物"],
        "item": ["Gegenstand", "Objet", "Objeto", "Oggetto", "Objeto", "Voorwerp", "Przedmiot", "アイテム"]
    ]

    /// `tags` with an English kind of picture written in `language`, the English name of it.
    static func withLocalKindWords(_ tags: [String], language: String) -> [String] {
        // The order of the words in `kindWords`, the languages after English.
        let languages = ["German", "French", "Spanish", "Italian", "Portuguese", "Dutch", "Polish", "Japanese"]
        guard let index = languages.firstIndex(of: language) else { return tags }
        return GeneratedTagRules.cleaned(tags.map { kindWords[$0.lowercased()]?[index] ?? $0 })
    }

    // MARK: - Prompts

    static func summaryPrompt(_ summary: String, language: String) -> String {
        """
        Translate this description of a picture into \(language). Answer with the translation only.

        \(summary)
        """
    }

    /// One question for the title and one for the tags, each answered with the text alone: the model answers a question with
    /// two labelled lines in the language of the labels ("Titel:") or leaves one of them out, which no parser can rely on.
    static func titlePrompt(title: String, summary: String, language: String) -> String {
        """
        Write a title of 2 to 5 words in \(language) for the picture that this description tells about. Use the words of the \
        description where you can. Answer with the title only.

        Description: \(summary)
        Title in another language: \(title)
        """
    }

    static func tagsPrompt(tags: [String], summary: String, language: String) -> String {
        """
        Write \(tags.count) short keywords in \(language) for the picture that this description tells about, each of one to \
        three words. Use the words of the description where you can. Answer with the keywords only, separated by commas.

        Description: \(summary)
        Keywords in another language: \(tags.joined(separator: ", "))
        """
    }

    /// The title out of an answer: its first line, without a label ("Titel:"), bullet or quotes.
    static func title(fromAnswer answer: String) -> String? {
        guard let line = answer.split(whereSeparator: \.isNewline).map({ String($0) }).first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else {
            return nil
        }
        let title = withoutDecoration(line)
        return title.isEmpty || title.split(separator: " ").count > 8 ? nil : title
    }

    /// The tags out of an answer: separated by commas or lines, without labels, bullets, numbers or quotes.
    static func tags(fromAnswer answer: String) -> [String] {
        let parts = answer.split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == ";" }).map { withoutDecoration(String($0)) }
        var seen = Set<String>()
        return parts.filter { !$0.isEmpty && $0.split(separator: " ").count <= GeneratedTagRules.maximumWordsPerTag }
            .filter { seen.insert($0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)).inserted }
    }

    /// `text` without a leading label up to a colon ("Schlagwörter: Turm"), bullet or number, and without quotes and a final dot.
    private static func withoutDecoration(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // A label is one word before a colon ("Titel:", "Schlagwörter:").
        if let colon = result.firstIndex(of: ":") {
            let label = result[..<colon]
            if !label.isEmpty, label.count <= 20, !label.contains(" ") { result = String(result[result.index(after: colon)...]) }
        }
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        while let first = result.first, "-•*–—".contains(first) {
            result.removeFirst()
            result = result.trimmingCharacters(in: .whitespaces)
        }
        // A list number ("1. Dunkler Turm"), but not the number of a short name ("2. Stock").
        if result.split(separator: " ").count > 2, let match = result.range(of: #"^\d{1,2}[.)]\s+"#, options: .regularExpression) {
            result.removeSubrange(match)
        }
        return result.trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”„‚‘’«» .*"))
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
        // Two questions, each answered with the text alone. An answer that cannot be used is asked once more; a title or tags
        // that stay unusable are the ones that were there, still in the wrong language but not lost.
        var title = analysis.title
        for _ in 0..<2 {
            let answer = try await session.respond(to: titlePrompt(title: analysis.title, summary: summary, language: language))
            if let read = Self.title(fromAnswer: answer.content) {
                title = read
                break
            }
        }
        var tags = analysis.tags
        for _ in 0..<2 {
            let answer = try await session.respond(to: tagsPrompt(tags: analysis.tags, summary: summary, language: language))
            let read = Self.tags(fromAnswer: answer.content)
            if read.count >= GeneratedTagRules.countRange.lowerBound {
                tags = read
                break
            }
        }
        return (title, tags)
    }
}

#endif

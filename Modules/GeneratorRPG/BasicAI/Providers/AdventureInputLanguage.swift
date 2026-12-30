// @copyright André Trettin

import CoreRPG
import Foundation
import FoundationModels
import NaturalLanguage
import os.log

/// The language an adventure's or a map's text is written in, told to the model when it is not the
/// output language: without it, the model copies common words of the input language (compound
/// nouns above all) into the title, the summary and the tags of the output language.
enum AdventureInputLanguage {

    /// Least probability of the dominant language before the text counts as written in it.
    static let minimumConfidence = 0.6

    /// The English name ("German") of the language `text` is written in, or nil when it is
    /// `outputLanguage` (the English name of an `OutputLanguage`) or not clear. Runs off the
    /// caller's actor: the recognizer reads the whole text. The targets of markdown links are left
    /// out: their module names and ids make an English text look partly French or Indonesian.
    /// - Parameter confidence: least probability of the dominant language, `minimumConfidence`
    ///   by default.
    @concurrent
    static func differingLanguage(of text: String, outputLanguage: String, confidence: Double = minimumConfidence) async -> String? {
        await detectedDifference(of: text, outputLanguage: outputLanguage, confidence: confidence)?.name
    }

    /// `differingLanguage` with how sure the recognizer is.
    static func detectedDifference(
        of text: String, outputLanguage: String, confidence: Double = minimumConfidence
    ) async -> (name: String, confidence: Double)? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text.replacing(#/\]\([^)]*\)/#, with: "]"))
        guard let best = recognizer.languageHypotheses(withMaximum: 2).max(by: { $0.value < $1.value }),
              best.value >= confidence,
              let name = Locale(identifier: "en").localizedString(forLanguageCode: best.key.rawValue),
              name.caseInsensitiveCompare(outputLanguage) != .orderedSame else {
            return nil
        }
        return (name, best.value)
    }

    /// The rule for the instructions when the text is in `inputLanguage`, the output in
    /// `outputLanguage`.
    static func instruction(inputLanguage: String, outputLanguage: String, text: String = "adventure") -> String {
        """
        The \(text) text is written in \(inputLanguage), but all output is in \(outputLanguage). \
        Translate every \(inputLanguage) common word of the summary, the title and the tags into \
        \(outputLanguage), compound nouns too. Only the names of persons, families and named \
        places stay as they are; a \(inputLanguage) word for a thing, a creature, a group of people \
        or a kind of place is translated. A word is no name just because it starts with a capital \
        letter or is a link.
        """
    }

    /// The line for the prompt, before the list of what to provide.
    static func promptNote(inputLanguage: String, outputLanguage: String, text: String = "adventure") -> String {
        """
        The \(text) is written in \(inputLanguage). Translate every \(inputLanguage) common word \
        into \(outputLanguage), compound nouns too, also when it starts with a capital letter or is \
        a link; only the names of persons and named places stay.
        """
    }

    // MARK: - Tag translation

    /// Greedy: a translation has one right answer, and sampling sometimes kept the input word.
    static let translationOptions = GenerationOptions(samplingMode: .greedy)

    /// The content tags in `outputLanguage`, translated in a second, small generation. Even with
    /// `instruction(inputLanguage:outputLanguage:)` the main generation keeps compound nouns of the
    /// input language in its tags, taking them for names; asked only to translate a short list, the
    /// model translates them. The summary (already in `outputLanguage`) gives each tag the meaning
    /// it has in this adventure: translated alone, single words got the wrong sense ("Mummy" became
    /// the German word for mother). `nil` when the generation fails or returns another number of
    /// tags: the untranslated tags are kept then. Only a cancellation is thrown.
    static func translatedTags(
        _ tags: [String],
        summary: String,
        inputLanguage: String,
        outputLanguage: String,
        text: String = "adventure",
        subject: FoundationModelsErrorHandler.Subject = .adventure
    ) async throws -> [String]? {
        guard !tags.isEmpty else { return nil }
        let session = LanguageModelSession(instructions: translationInstructions(inputLanguage: inputLanguage, outputLanguage: outputLanguage, text: text))
        let prompt = """
        Summary of the \(text):
        \(UntrustedPromptText.fenced(summary))

        Tags:
        \(UntrustedPromptText.fenced(tags.joined(separator: "\n")))

        Translate these \(tags.count) tags into \(outputLanguage) with the meaning they have in this \
        \(text), one translated tag for each tag, in the same order.
        """
        do {
            let translated = try await AnalyzerRunner.run(subject: subject, retriesGuardrailOnce: true) {
                try await session.respond(to: prompt, generating: AdventureTagTranslation.self, options: translationOptions).content.tags
            }
            return accepted(translated, for: tags)
        } catch {
            try Task.checkCancellation()
            Logger.generatorRPG.notice("Tag translation failed, keeping the tags: \(error.localizedDescription, privacy: .private)")
            return nil
        }
    }

    /// The translated tags when there is one non-empty tag for each original tag; nil otherwise.
    static func accepted(_ translated: [String], for tags: [String]) -> [String]? {
        let trimmed = translated.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard trimmed.count == tags.count, trimmed.allSatisfy({ !$0.isEmpty }) else { return nil }
        return trimmed
    }

    static func translationInstructions(inputLanguage: String, outputLanguage: String, text: String = "adventure") -> String {
        """
        Translate the tags of a tabletop role-playing game \(text) from \(inputLanguage) into \
        \(outputLanguage). Translate every word. A compound word is translated by its parts into \
        the \(outputLanguage) words with the same meaning, also when it starts with a capital letter. \
        Only the names of persons and families stay as they are. A tag that is already in \
        \(outputLanguage) stays as it is. Each translated tag has 1 to \
        \(GeneratedTagRules.maximumWordsPerTag) words.
        \(UntrustedPromptText.instruction)
        """
    }
}

/// The content tags of an adventure, translated into the output language
/// (`AdventureInputLanguage.translatedTags`).
@Generable(description: "Tags translated into the output language")
struct AdventureTagTranslation: Equatable, Sendable {
    @Guide(description: "The same tags in the same order, each one translated into the output language")
    var tags: [String]
}

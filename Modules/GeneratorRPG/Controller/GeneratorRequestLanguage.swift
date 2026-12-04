// @copyright André Trettin

#if !os(tvOS)

import Foundation
import NaturalLanguage

/// The language a game master wrote a request in. The model is told it explicitly: the sheet index
/// in the prompt is often in another language (an English adventure, a German request), and the
/// model answers in the language of the longest text it sees rather than in the one it was asked in.
enum GeneratorRequestLanguage {
    /// Least probability of the dominant language before the request counts as written in it.
    static let minimumConfidence = 0.6

    /// The English name ("German") of the language `text` is written in, or nil when it is not
    /// clear (a single word, names only).
    static func name(of text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first,
              best.value >= minimumConfidence else {
            return nil
        }
        return Locale(identifier: "en").localizedString(forLanguageCode: best.key.rawValue)
    }

    /// The text the language of a request is read from: a refinement's fixed English sentence is
    /// left out, as are the block markers, so the language is that of the entry.
    static func languageText(ofRequest request: String) -> String {
        UntrustedPromptText.withoutMarkers(request.replacing(GeneratorController.refineRequest, with: ""))
    }

    /// `answerLine(for:)` of a request as it reaches the prompt, a refinement included.
    static func answerLine(forRequest request: String) -> String {
        answerLine(for: languageText(ofRequest: request))
    }

    /// The prompt line that fixes the language of the answer: empty when the language is not clear.
    static func answerLine(for text: String) -> String {
        guard let name = name(of: text) else { return "" }
        return "Write the answer in \(name)."
    }
}

#endif

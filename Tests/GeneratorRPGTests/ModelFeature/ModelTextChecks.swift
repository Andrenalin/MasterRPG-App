// @copyright André Trettin

#if !os(tvOS)

import Foundation
import NaturalLanguage

/// Rules the model feature evaluations share. Pure, so they are unit-tested without Apple Intelligence.
enum ModelTextChecks {
    /// Whether `text` reads as `language`. Meant for a few sentences: the recognizer guesses on single words.
    static func isWritten(in language: NLLanguage, _ text: String) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        return recognizer.dominantLanguage == language
    }

    /// The words of `text` in lower case and without diacritics.
    static func words(of text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    /// Whether no two of `texts` are the same, case and diacritics ignored.
    static func areDistinct(_ texts: [String]) -> Bool {
        Set(texts.map { words(of: $0).joined(separator: " ") }).count == texts.count
    }

    static func hasDigits(_ text: String) -> Bool {
        text.contains(where: \.isNumber)
    }

    /// Dice notation ("2W6", "1d20") or a bonus ("+2"): numbers of game rules.
    static func hasGameNumbers(_ text: String) -> Bool {
        text.contains(#/\b\d*[dDwW]\d+\b|(^|\s)[+−]\d+/#)
    }

    /// Whether `text` begins by talking to the reader ("Sure, here is …") instead of being the content.
    static func opensLikeChat(_ text: String) -> Bool {
        let openings = [
            "sure", "certainly", "of course", "absolutely", "here is", "here are", "here's", "as an ai",
            "naturlich", "gerne", "klar", "hier ist", "hier sind", "als ki"
        ]
        let start = words(of: String(text.prefix(40))).joined(separator: " ")
        return openings.contains { opening in
            let folded = words(of: opening).joined(separator: " ")
            return start == folded || start.hasPrefix(folded + " ")
        }
    }

    /// Share of the words of `source` (three letters or more) that `text` holds, 0...1.
    static func recall(of source: String, in text: String) -> Double {
        let wanted = words(of: source).filter { $0.count >= 3 }
        guard !wanted.isEmpty else { return 1 }
        let found = Set(words(of: text))
        return Double(wanted.count(where: found.contains)) / Double(wanted.count)
    }
}

#endif

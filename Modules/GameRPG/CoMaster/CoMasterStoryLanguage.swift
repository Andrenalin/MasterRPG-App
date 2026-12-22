// @copyright André Trettin

import AdventureRPG
import Foundation
import NaturalLanguage

/// The language a Solo Game's story is written in. The generator writes the story, the rooms and their descriptions in its output
/// language, which an Adventure does not store; the words the game adds around them (the buttons, the notes) follow it by what the
/// story says.
enum CoMasterStoryLanguage {
    /// The locale of the story's language when the app has words for it, otherwise `fallback`.
    static func locale(
        of tree: CoMasterTree,
        supported: [String] = Bundle.module.localizations,
        fallback: Locale = .current
    ) -> Locale {
        let text = tree.allNodes.map { "\($0.name). \($0.text)" }.joined(separator: "\n")
        return locale(ofText: String(text.prefix(4000)), supported: supported, fallback: fallback)
    }

    static func locale(ofText text: String, supported: [String], fallback: Locale) -> Locale {
        guard !text.isEmpty else { return fallback }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first, best.value >= 0.6,
              supported.contains(best.key.rawValue) else { return fallback }
        return Locale(identifier: best.key.rawValue)
    }
}

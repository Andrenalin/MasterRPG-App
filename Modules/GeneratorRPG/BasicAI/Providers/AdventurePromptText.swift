// @copyright André Trettin

import CoreRPG
import Foundation

/// The adventure text as the model sees it. `TextSummaryExtractionFormatter.formatEntries` and
/// `compactText(for:)` write "Adventure: <name>" and "- <scene>: <content>" lines; this turns them
/// into the story `AdventureSummaryAnalyzer` sends to the model, in the same line format: sentences
/// that only name the character level or the number of player characters are left out (code reads
/// both with `AdventurePartyFacts` from the whole original text), and a scene that held nothing
/// else is left out with them. Without them the model no longer types an investigation by its
/// last location and keeps its summary short (`Docu/ADVENTURE_EVAL_REPORT.md`). Numbering the
/// scenes measured no effect. A text without scene lines is returned as it is.
enum AdventurePromptText {
    struct Scene: Equatable {
        var name: String
        var content: String
    }

    /// Sentences with more words than this tell the story even when they name a count.
    static let maximumPartySentenceWords = 12

    static func reshaped(_ text: String) -> String {
        let (name, scenes) = parsed(text)
        guard !scenes.isEmpty else { return text }
        let storyScenes = scenes.compactMap(withoutPartyFacts)
        guard !storyScenes.isEmpty else { return text }

        var lines: [String] = []
        if let name {
            lines.append("Adventure: \(name)")
            lines.append("")
        }
        for scene in storyScenes {
            lines.append(scene.content.isEmpty ? "- \(scene.name)" : "- \(scene.name): \(scene.content)")
        }
        return lines.joined(separator: "\n")
    }

    /// The name line ("Adventure: <name>") and the scene lines ("- <scene>: <content>"); a line
    /// after a scene line that starts no scene continues its content.
    static func parsed(_ text: String) -> (name: String?, scenes: [Scene]) {
        var name: String?
        var scenes: [Scene] = []
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("- ") {
                let body = trimmed.dropFirst(2)
                if let colon = body.range(of: ": ") {
                    scenes.append(Scene(
                        name: String(body[..<colon.lowerBound]).trimmingCharacters(in: .whitespaces),
                        content: String(body[colon.upperBound...]).trimmingCharacters(in: .whitespaces)
                    ))
                } else {
                    scenes.append(Scene(name: String(body).trimmingCharacters(in: .whitespaces), content: ""))
                }
            } else if trimmed.isEmpty {
                continue
            } else if var last = scenes.popLast() {
                last.content = last.content.isEmpty ? trimmed : last.content + "\n" + trimmed
                scenes.append(last)
            } else if name == nil {
                let value = trimmed.range(of: ": ").map { String(trimmed[$0.upperBound...]) } ?? trimmed
                let cleaned = value.trimmingCharacters(in: .whitespaces)
                name = cleaned.isEmpty ? nil : cleaned
            }
        }
        return (name, scenes)
    }

    /// The scene without its party sentences; nil when nothing of the story is left.
    static func withoutPartyFacts(_ scene: Scene) -> Scene? {
        guard !scene.content.isEmpty else {
            return isPartySentence(scene.name) ? nil : scene
        }
        let story = sentences(in: scene.content).filter { !isPartySentence($0) }
        guard !story.isEmpty else { return nil }
        return Scene(name: scene.name, content: story.joined(separator: " "))
    }

    /// A short sentence that names a character level or a number of player characters.
    static func isPartySentence(_ sentence: String) -> Bool {
        let words = sentence.split { $0.isWhitespace }.count
        guard words > 0, words <= maximumPartySentenceWords else { return false }
        let facts = AdventurePartyFacts(text: sentence)
        return facts.levels != nil || facts.characters != nil
    }

    /// The sentences of `text`: a break after ".", "!" or "?" followed by a space or a line
    /// break. A period after a number is an ordinal ("der 9. Stufe") unless a capitalized word
    /// other than a level word follows it.
    static func sentences(in text: String) -> [String] {
        let characters = Array(text)
        var result: [String] = []
        var current = ""
        for (index, character) in characters.enumerated() {
            current.append(character)
            guard ".!?".contains(character),
                  index + 1 < characters.count, characters[index + 1].isWhitespace else { continue }
            if character == ".", index > 0, characters[index - 1].isNumber,
               !startsSentence(String(characters[(index + 1)...])) {
                continue
            }
            let sentence = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !sentence.isEmpty { result.append(sentence) }
            current = ""
        }
        let last = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !last.isEmpty { result.append(last) }
        return result
    }

    /// Words an ordinal number comes before: "9. Stufe", "5. level".
    private static let ordinalNouns: Set<String> = [
        "stufe", "stufen", "level", "levels", "niveau", "nivel", "livello", "grad", "charakterstufe"
    ]

    /// Whether the text after a number's period starts a new sentence: a capitalized word that is
    /// no level word.
    private static func startsSentence(_ rest: String) -> Bool {
        let word = rest.drop { $0.isWhitespace }.prefix { $0.isLetter }
        guard let first = word.first, first.isUppercase else { return false }
        return !ordinalNouns.contains(word.lowercased())
    }
}

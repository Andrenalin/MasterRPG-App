// @copyright André Trettin

import Foundation

/// Mends the labels of a stat block that Vision misread ("Bewatinung" for "Bewaffnung"). The stat block of a picture is small
/// type; Vision reads its labels with a letter or two wrong, and a misspelled label is no label, so the creature loses its
/// values. A word is written as the label it is closest to when it has the same length, differs in a few letters only, and is no
/// word of the book itself.
enum AdventureStatBlockLabelMender {
    /// The labels, as they are written.
    static let labels = [
        "Bewaffnung", "Panzerung", "Rüstung", "Rüstungsklasse", "Beute", "Trophäe", "Erfahrungspunkte", "Trefferpunkte", "Lebenspunkte",
        "Initiative", "Bewegung", "Geschwindigkeit", "Fertigkeiten", "Talente", "Zauber", "Sprachen", "Angriff", "Verteidigung",
        "Herausforderungsgrad", "Schwächen", "Resistenzen", "Immunitäten", "Rettungswürfe", "Besonderheiten", "Eigenschaften"
    ]

    /// A word of fewer letters than this is a label only with a colon after it ("Beute:"): a short word may be another word.
    static let minimumLettersWithoutColon = 8
    /// A word may differ from its label in this many letters: one for a short label, two for a long one.
    static let longLabelLetters = 8

    /// `text` with each word that is a misreading of a label written as the label. `knownWords` are the folded words of the book
    /// (`AdventureImageText.knownWords`): a word of the book is right as it is.
    static func mended(_ text: String, knownWords: Set<String>) -> String {
        text.split(separator: " ", omittingEmptySubsequences: false).map { token -> String in
            let word = String(token)
            guard let start = word.firstIndex(where: \.isLetter), let end = word.lastIndex(where: \.isLetter) else { return word }
            let core = String(word[start...end])
            guard core.allSatisfy(\.isLetter) else { return word }
            let hasColon = word[word.index(after: end)...].hasPrefix(":")
            guard let label = label(for: core, hasColon: hasColon, knownWords: knownWords) else { return word }
            return String(word[..<start]) + cased(label, like: core) + String(word[word.index(after: end)...])
        }.joined(separator: " ")
    }

    /// The label `word` is a misreading of; `nil` when it is none, is right, or is a word of the book.
    static func label(for word: String, hasColon: Bool, knownWords: Set<String>) -> String? {
        let folded = AdventureImageText.foldedLetters(word)
        guard folded.count >= 5, !knownWords.contains(folded) else { return nil }
        var best: (label: String, distance: Int)?
        var tied = false
        for label in labels {
            let target = AdventureImageText.foldedLetters(label)
            guard target.count == folded.count else { continue }
            let allowed = target.count >= longLabelLetters ? 2 : 1
            let distance = zip(folded, target).filter { $0 != $1 }.count
            guard distance > 0, distance <= allowed else { continue }
            guard hasColon || target.count >= minimumLettersWithoutColon else { continue }
            if let current = best {
                if distance < current.distance { best = (label, distance); tied = false } else if distance == current.distance { tied = true }
            } else {
                best = (label, distance)
            }
        }
        return tied ? nil : best?.label
    }

    private static func cased(_ label: String, like word: String) -> String {
        if word.allSatisfy({ !$0.isLowercase }) { return label.uppercased() }
        if word.first?.isUppercase == true { return label.prefix(1).uppercased() + label.dropFirst() }
        return label.lowercased()
    }
}

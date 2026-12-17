// @copyright André Trettin

#if !os(tvOS)

import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

@testable import GeneratorRPG

/// Tells a line of words from a line of the recognizer's noise. Vision reads small type of a picture wrongly on some systems
/// ("Ilaber ak: nol. sind the vie"); such a line is no text a person could miss, so the completeness check leaves it out. A
/// word is known when the book has it (its own text, in any form) or the system's German or English spelling knows it.
struct PdfReadableLine {
    /// The words of the text of the book, folded: what the book itself says is no noise.
    private let vocabulary: Set<String>

    /// A line with fewer letters in a word does not count the word (a "der" or "im" is in every line of noise too).
    static let minimumWordLetters = 3
    /// This share of the counted words must be known for the line to be text.
    static let minimumKnownShare = 0.6

    init(text: AdventureText) {
        var words: Set<String> = []
        for section in text.sections {
            for word in Self.words(of: section.title + " " + section.content) { words.insert(word) }
        }
        vocabulary = words
    }

    /// The letters of each word of `text`, folded, for the words with at least `minimumWordLetters`.
    static func words(of text: String) -> [String] {
        text.split { !$0.isLetter }.map(String.init).compactMap { piece in
            let folded = piece.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            return folded.count >= minimumWordLetters ? folded : nil
        }
    }

    /// The line is made of known words.
    @MainActor
    func isText(_ line: String) -> Bool {
        // The books are German and English: letters of another script (the Cyrillic names on a map picture) are no text to miss.
        guard line.unicodeScalars.filter(\.properties.isAlphabetic).allSatisfy({ $0.value < 0x250 }) else { return false }
        let pieces = line.split { !$0.isLetter }.map(String.init).filter { $0.count >= Self.minimumWordLetters }
        guard !pieces.isEmpty else { return false }
        let known = pieces.filter { piece in
            let folded = piece.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            return vocabulary.contains(folded) || Self.systemKnows(piece)
        }
        return Double(known.count) / Double(pieces.count) >= Self.minimumKnownShare
    }

    /// The system's spelling of German or English accepts the word.
    @MainActor
    private static func systemKnows(_ word: String) -> Bool {
        let range = NSRange(location: 0, length: (word as NSString).length)
        for language in ["de", "en"] {
            #if canImport(UIKit)
            if UITextChecker().rangeOfMisspelledWord(in: word, range: range, startingAt: 0, wrap: false, language: language).location == NSNotFound {
                return true
            }
            #elseif canImport(AppKit)
            if NSSpellChecker.shared.checkSpelling(of: word, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound {
                return true
            }
            #endif
        }
        return false
    }
}

#endif

// @copyright André Trettin

import Foundation

@testable import GeneratorRPG

/// Checks that the text read from a PDF has what somebody made of that PDF by hand.
///
/// The hand-made Adventure is no exact answer: its entries are curated (chapters merged, maps
/// linked, texts rewritten, some chapters left out). So only the recall can be measured: an entry
/// with running text counts as found when its first and its last words are in the text read.
struct AdventureReferenceResult: Sendable {
    /// Entries with enough text to be compared.
    var considered: [String] = []
    /// Both ends found.
    var found: [String] = []
    /// Only the start found: the text read breaks inside the entry, or the entry was cut short by hand.
    var startOnly: [String] = []

    var recall: Double { considered.isEmpty ? 1 : Double(found.count) / Double(considered.count) }
    var startRecall: Double { considered.isEmpty ? 1 : Double(found.count + startOnly.count) / Double(considered.count) }
    var missing: [String] { considered.filter { !found.contains($0) && !startOnly.contains($0) } }

    var summary: String {
        "\(considered.count) entries with text, both ends found \(found.count), start only \(startOnly.count), missing \(missing)"
    }
}

enum AdventureReferenceCheck {
    /// Entries with fewer letters are links, one-liners and headings.
    static let minimumLetters = 150
    /// Letters at each end that are compared.
    static let edgeLetters = 60
    /// Where the second window for the start begins.
    static let laterStart = 120
    /// Letters of an edge that may differ (10 %).
    static let allowedDistance = 6
    /// Letters of the n-grams the text read is indexed with.
    static let gramLength = 10

    /// The content without what was added in the app: links (`[text](RPG://…)`) and markdown.
    static func plainText(_ content: String) -> String {
        content
            .replacing(/\[([^\]]*)\]\([^)]*\)/, with: "")
            .replacingOccurrences(of: "**", with: "")
    }

    static func check(_ entries: [AdventureReferenceEntry], against text: AdventureText) -> AdventureReferenceResult {
        let index = FoldedIndex(AdventureEvaluator.folded(text.sections.map { $0.title + " " + $0.content }.joined(separator: " ")))
        var result = AdventureReferenceResult()
        for entry in entries {
            let letters = AdventureEvaluator.folded(plainText(entry.content))
            guard letters.count >= minimumLetters else { continue }
            let label = "\(entry.adventure): \(entry.name)"
            result.considered.append(label)
            // An entry may start with a line written by hand (a heading, the system and level), so a
            // second window after it counts as the start too.
            let heads = [0, laterStart].filter { $0 + edgeLetters <= letters.count }.map { Array(letters[$0..<$0 + edgeLetters]) }
            let tail = Array(letters.suffix(edgeLetters))
            guard heads.contains(where: { index.distance(of: $0).map { $0 <= allowedDistance } ?? false }) else { continue }
            if let tailDistance = index.distance(of: tail), tailDistance <= allowedDistance {
                result.found.append(label)
            } else {
                result.startOnly.append(label)
            }
        }
        return result
    }

    /// How much of an entry is somewhere in the text, in any order and under any title: the share
    /// of its letters that lie in a run of `gramLength` letters the text has too (one wrong letter
    /// costs `gramLength` letters of cover, so a few misreads do not hide much). Only whether the
    /// text is there counts, not where.
    struct Coverage: Sendable {
        var label: String
        var letters: Int
        var covered: Int
        /// The stretches of at least `minimumGap` letters that the text lacks (folded letters).
        var gaps: [String]
        var share: Double { letters == 0 ? 1 : Double(covered) / Double(letters) }
    }

    static let minimumGap = 25

    static func coverage(of entries: [AdventureReferenceEntry], in text: AdventureText) -> [Coverage] {
        let index = FoldedIndex(AdventureEvaluator.folded(text.sections.map { $0.title + " " + $0.content }.joined(separator: " ")))
        return entries.compactMap { entry in
            let letters = AdventureEvaluator.folded(plainText(entry.content))
            guard letters.count >= minimumLetters else { return nil }
            var covered = [Bool](repeating: false, count: letters.count)
            for start in 0...(letters.count - gramLength) where index.contains(Array(letters[start..<start + gramLength])) {
                for position in start..<start + gramLength { covered[position] = true }
            }
            var gaps: [String] = []
            var open: Int?
            for position in 0...letters.count {
                let missing = position < letters.count && !covered[position]
                if missing, open == nil { open = position }
                if !missing, let from = open {
                    if position - from >= minimumGap { gaps.append(String(letters[from..<position])) }
                    open = nil
                }
            }
            return Coverage(label: "\(entry.adventure): \(entry.name)", letters: letters.count, covered: covered.filter { $0 }.count, gaps: gaps)
        }
    }

    /// The folded text with its n-grams: a phrase is looked up by the places its pieces are, and the
    /// edit distance is only worked out around them (the text of a book has half a million letters).
    struct FoldedIndex {
        let characters: [Character]
        private var grams: [String: [Int]] = [:]

        init(_ characters: [Character]) {
            self.characters = characters
            guard characters.count >= AdventureReferenceCheck.gramLength else { return }
            for start in 0...(characters.count - AdventureReferenceCheck.gramLength) {
                grams[String(characters[start..<start + AdventureReferenceCheck.gramLength]), default: []].append(start)
            }
        }

        func contains(_ gram: [Character]) -> Bool {
            grams[String(gram)] != nil
        }

        /// The least edit distance of `needle` to a part of the text, or `nil` when none of its pieces is in the text.
        func distance(of needle: [Character]) -> Int? {
            let length = AdventureReferenceCheck.gramLength
            guard needle.count >= length else { return nil }
            var starts: Set<Int> = []
            var offset = 0
            while offset + length <= needle.count {
                for hit in grams[String(needle[offset..<offset + length])] ?? [] {
                    starts.insert(hit - offset)
                    if starts.count >= 40 { break }
                }
                offset += length
            }
            guard !starts.isEmpty else { return nil }
            let slack = 8
            return starts.map { start in
                let lower = max(0, start - slack)
                let upper = min(characters.count, start + needle.count + slack)
                return AdventureEvaluator.approximateDistance(of: needle, in: Array(characters[lower..<upper]))
            }.min()
        }
    }
}

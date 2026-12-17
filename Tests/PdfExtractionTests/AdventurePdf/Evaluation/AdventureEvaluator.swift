// @copyright André Trettin

import Foundation

@testable import GeneratorRPG

/// How far the text read from a PDF is from what a person reads off its pages.
struct AdventureEvaluation: Sendable {
    struct Match: Sendable {
        var expected: AdventureExpectedSection
        /// The index of the section found for it.
        var sectionIndex: Int?
        /// Words of the section title that are not words of the expected title (the cover's credits).
        var extraWords: Int = 0
        /// `nil` when the expected section has no start to check.
        var startsRight: Bool?
        var phrasesFound = 0
        var onRightPage = false
    }

    var matches: [Match]
    /// Titles of the text that no expected section matches: parts of a picture, a map label, a misread.
    var unexpectedTitles: [String]
    var titleCount: Int
    var titleWordCount: Int
    var extraWordCount: Int
    var sentinelsFound: [String]
    var sentinelsMissing: [String]
    var imageSentinelsFound: [String]
    var imageSentinelsMissing: [String]

    private func share(_ count: Int, of total: Int) -> Double { total == 0 ? 1 : Double(count) / Double(total) }

    /// Expected sections that were found.
    var titleRecall: Double { share(matches.count { $0.sectionIndex != nil }, of: matches.count) }

    /// Consecutive found sections that come in the expected order.
    var order: Double {
        let indices = matches.compactMap(\.sectionIndex)
        guard indices.count > 1 else { return 1 }
        return share(zip(indices, indices.dropFirst()).count { $0 <= $1 }, of: indices.count - 1)
    }

    /// Found sections that start on the expected page.
    var pageAgreement: Double {
        share(matches.count { $0.sectionIndex != nil && $0.onRightPage }, of: matches.count { $0.sectionIndex != nil })
    }

    /// Found sections with a start to check whose text starts right.
    var contentStart: Double {
        let checked = matches.filter { $0.startsRight != nil }
        return share(checked.count { $0.startsRight == true }, of: checked.count)
    }

    /// Phrases of stat blocks that are in their sections.
    var phraseRecall: Double {
        let total = matches.reduce(0) { $0 + $1.expected.contains.count }
        return share(matches.reduce(0) { $0 + $1.phrasesFound }, of: total)
    }

    /// Titles of the text that are no expected title, as a share of all titles.
    var junkShare: Double { share(unexpectedTitles.count, of: titleCount) }

    /// Words in matched titles that are not in the expected title, as a share of all title words.
    var titleNoise: Double { share(extraWordCount, of: titleWordCount) }

    var sentinelRecall: Double { share(sentinelsFound.count, of: sentinelsFound.count + sentinelsMissing.count) }

    var imageSentinelRecall: Double { share(imageSentinelsFound.count, of: imageSentinelsFound.count + imageSentinelsMissing.count) }

    var summary: String {
        func percent(_ value: Double) -> String { "\(Int((value * 100).rounded())) %" }
        let missing = matches.filter { $0.sectionIndex == nil }.map(\.expected.title)
        return """
        titles \(percent(titleRecall)) (missing \(missing)), order \(percent(order)), page \(percent(pageAgreement)), \
        content start \(percent(contentStart)), phrases \(percent(phraseRecall)), \
        junk \(percent(junkShare)) \(unexpectedTitles), title noise \(percent(titleNoise)), \
        sentences \(percent(sentinelRecall)) (missing \(sentinelsMissing)), \
        image sentences \(percent(imageSentinelRecall)) (missing \(imageSentinelsMissing))
        """
    }
}

enum AdventureEvaluator {

    static func evaluate(_ text: AdventureText, against truth: AdventureGroundTruth) -> AdventureEvaluation {
        let sections = text.sections
        var matches: [AdventureEvaluation.Match] = []
        var used: Set<Int> = []
        var last = -1
        for expected in truth.sections {
            var match = AdventureEvaluation.Match(expected: expected)
            if let found = bestSection(for: expected.title, in: sections, after: last) {
                let section = sections[found.index]
                // The extra words of a title joined from several are counted once.
                if used.insert(found.index).inserted { match.extraWords = found.extraWords }
                last = found.index
                match.sectionIndex = found.index
                match.onRightPage = section.firstPage == expected.page
                if let start = expected.startsWith {
                    match.startsRight = startsWith(section.content, start)
                }
                match.phrasesFound = expected.contains.count { contains(section.content, $0) }
            }
            matches.append(match)
        }

        let judged = sections.indices.filter { sections[$0].firstPage <= (truth.lastPage ?? .max) && !sections[$0].title.isEmpty }
        let unexpected = judged.filter { !used.contains($0) }.map { sections[$0].title }
        let titled = judged.map { sections[$0] }
        let all = folded(sections.map { $0.title + " " + $0.content }.joined(separator: " "))
        let sentinels = truth.sentinels.map { ($0, approximateDistance(of: folded($0), in: all) == 0) }
        let images = truth.imageSentinels.map { sentence -> (String, Bool) in
            let needle = folded(sentence)
            return (sentence, approximateDistance(of: needle, in: all) <= Int(Double(needle.count) * imageTolerance))
        }
        return AdventureEvaluation(
            matches: matches,
            unexpectedTitles: unexpected,
            titleCount: titled.count,
            titleWordCount: titled.reduce(0) { $0 + words(of: $1.title).count },
            extraWordCount: matches.reduce(0) { $0 + $1.extraWords },
            sentinelsFound: sentinels.filter(\.1).map(\.0),
            sentinelsMissing: sentinels.filter { !$0.1 }.map(\.0),
            imageSentinelsFound: images.filter(\.1).map(\.0),
            imageSentinelsMissing: images.filter { !$0.1 }.map(\.0)
        )
    }

    // MARK: - Titles

    /// Share of the letters of an image sentence that may differ: Vision reads small type with a
    /// few mistakes.
    static let imageTolerance = 0.15

    /// The words of a title that count: lowercase, without diacritics, three characters or more
    /// ("–", "&", "im" are no evidence).
    static func words(of title: String) -> [String] {
        title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 3 }
    }

    /// Letters a word of this length may be wrong in: Vision misreads one or two letters of a long
    /// title, and none of a short word.
    static func tolerance(forLength length: Int) -> Int {
        switch length {
        case ..<5: 0
        case 5..<8: 1
        default: 2
        }
    }

    /// Whether every word of `expected` is a word of `actual`, give or take a misread letter, and
    /// how many words of `actual` are no word of `expected`.
    static func titleMatch(expected: String, actual: String) -> (matches: Bool, extraWords: Int) {
        let wanted = words(of: expected)
        var rest = words(of: actual)
        guard !wanted.isEmpty else { return (false, 0) }
        for word in wanted {
            guard let index = rest.firstIndex(where: { editDistance(Array(word), Array($0)) <= tolerance(forLength: word.count) }) else {
                return (false, 0)
            }
            rest.remove(at: index)
        }
        return (true, rest.count)
    }

    /// The section whose title matches `title`: the one after `last` with the fewest extra words, or,
    /// when only earlier ones match, the earliest of them (the order is then wrong).
    static func bestSection(for title: String, in sections: [AdventureTextSection], after last: Int) -> (index: Int, extraWords: Int)? {
        var candidates: [(index: Int, extraWords: Int)] = []
        for (index, section) in sections.enumerated() {
            let match = titleMatch(expected: title, actual: section.title)
            if match.matches { candidates.append((index, match.extraWords)) }
        }
        // A title that directly follows another one is joined to it ("Der Turm – Eingang"), so one
        // section may answer for several expected sections that follow each other.
        let after = candidates.filter { $0.index >= last }
        let pool = after.isEmpty ? candidates : after
        return pool.min { ($0.extraWords, $0.index) < ($1.extraWords, $1.index) }
    }

    // MARK: - Content

    /// Letters and digits only, lowercase, without diacritics: spacing, hyphens and punctuation are
    /// no part of the comparison.
    static func folded(_ text: String) -> [Character] {
        Array(text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber })
    }

    /// Whether `content` starts with `start`, with a few characters of leeway for a stray line before it.
    static func startsWith(_ content: String, _ start: String) -> Bool {
        let needle = folded(start)
        let head = Array(folded(content).prefix(needle.count + 12))
        return approximateDistance(of: needle, in: head) == 0
    }

    /// Whether `content` has `phrase`, give or take `imageTolerance` of its letters.
    static func contains(_ content: String, _ phrase: String) -> Bool {
        let needle = folded(phrase)
        return approximateDistance(of: needle, in: folded(content)) <= Int(Double(needle.count) * imageTolerance)
    }

    // MARK: - Distances

    static func editDistance(_ a: [Character], _ b: [Character]) -> Int {
        var previous = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var row = [i + 1]
            for (j, y) in b.enumerated() {
                row.append(min(previous[j + 1] + 1, row[j] + 1, previous[j] + (x == y ? 0 : 1)))
            }
            previous = row
        }
        return previous[b.count]
    }

    /// The least edit distance between `needle` and any part of `haystack` (Sellers): 0 when the
    /// haystack has the needle word for word.
    static func approximateDistance(of needle: [Character], in haystack: [Character]) -> Int {
        guard !needle.isEmpty else { return 0 }
        var column = Array(0...needle.count)
        var best = column[needle.count]
        for character in haystack {
            var diagonal = column[0]
            column[0] = 0
            for row in 1...needle.count {
                let above = column[row]
                column[row] = min(column[row] + 1, column[row - 1] + 1, diagonal + (needle[row - 1] == character ? 0 : 1))
                diagonal = above
            }
            best = min(best, column[needle.count])
            if best == 0 { return 0 }
        }
        return best
    }
}

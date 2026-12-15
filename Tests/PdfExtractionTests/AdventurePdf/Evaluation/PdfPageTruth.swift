// @copyright André Trettin

import Foundation
import RPGResourcesDebug

@testable import GeneratorRPG

/// What a person reads off each page of a PDF, in reading order: the target of the PDF text reader.
///
/// File format (`<fixture>.truth.txt`, one block per line):
/// - `% …` a comment, `document: 1` the PDF of the export (default 0).
/// - `=== page 3` starts a page.
/// - `# Title` a heading, `@ Label` text drawn on a picture (a map's room number, a caption inside an
///   illustration): it is no part of the flow.
/// - Any other line is a paragraph (a list item, a table row, a line of a stat block), with words
///   that a line break cut joined again. A paragraph that goes on from the page or column before is
///   split there; a word cut by the break belongs to the page it starts on.
/// - `~` in front (`~# Title`, `~ paragraph`) marks text the PDF has only as pixels or outlines (a
///   title drawn as paths, a stat block that is a picture): it can only be read by OCR, so its words
///   may differ by a few letters (`PdfTruthScorer.tolerance`).
///
/// Page numbers and running headers are no part of the truth. Text on a picture is a label when it
/// is sparse (map numbers, a logo); a picture that is mostly text (a stat block) is content.
struct PdfPageTruth: Sendable {
    enum Kind: Sendable, Equatable {
        case heading
        case paragraph
        case label
    }

    struct Block: Sendable, Equatable {
        var kind: Kind
        var text: String
        /// Text the PDF has only as pixels or outlines: read by OCR.
        var isImageText = false
    }

    struct Page: Sendable {
        var number: Int
        var blocks: [Block]
    }

    var document = 0
    var pages: [Page] = []

    enum LoadError: Error { case missing(String) }

    static func load(named name: String) throws -> PdfPageTruth? {
        guard let url = ResourcesDebug.adventurePdfTruthUrl(named: name) else { return nil }
        return parse(try String(contentsOf: url, encoding: .utf8))
    }

    static func parse(_ text: String) -> PdfPageTruth {
        var truth = PdfPageTruth()
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("%") else { continue }
            if line.hasPrefix("document:") {
                truth.document = Int(line.dropFirst("document:".count).trimmingCharacters(in: .whitespaces)) ?? 0
            } else if line.hasPrefix("=== page ") {
                truth.pages.append(Page(number: Int(line.dropFirst("=== page ".count)) ?? truth.pages.count + 1, blocks: []))
            } else if !truth.pages.isEmpty {
                let isImageText = line.hasPrefix("~")
                let line = isImageText ? line.dropFirst().trimmingCharacters(in: .whitespaces) : line
                var block: Block = if line.hasPrefix("# ") {
                    Block(kind: .heading, text: String(line.dropFirst(2)))
                } else if line.hasPrefix("@ ") {
                    Block(kind: .label, text: String(line.dropFirst(2)))
                } else {
                    Block(kind: .paragraph, text: line)
                }
                block.isImageText = isImageText
                truth.pages[truth.pages.count - 1].blocks.append(block)
            }
        }
        return truth
    }

    /// `text` in the file format: a draft of the truth to correct by hand against the rendered pages.
    static func draft(of text: AdventureText, pageCount: Int, name: String, document: Int) -> String {
        var pages: [Int: [String]] = [:]
        for section in text.sections {
            for region in section.regions where !region.isContinuation {
                let flat = region.text.replacing("\n", with: " ").trimmingCharacters(in: .whitespaces)
                if region.isTitle {
                    pages[region.page, default: []].append(flat.isEmpty ? "# [picture title]" : "# \(flat)")
                } else if !flat.isEmpty {
                    pages[region.page, default: []].append(flat)
                }
            }
        }
        var lines = ["% Page truth of \"\(name)\". Draft from the reader: correct it against the rendered pages."]
        if document != 0 { lines.append("document: \(document)") }
        for number in 1...max(pageCount, 1) {
            lines.append("")
            lines.append("=== page \(number)")
            lines += pages[number] ?? []
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

/// How far the text a reader made is from the page truth: the words in order, and the headings.
struct PdfTruthScore: Sendable {
    /// Words that follow each other in the truth (missing) or in the text (extra), with their page.
    struct Run: Sendable {
        var page: Int
        var text: String
    }

    var truthWords = 0
    var actualWords = 0
    /// Words of the truth found in the text in the same order.
    var matched = 0
    /// Of `matched`, OCR words with a few letters misread (only words the PDF has as pixels).
    var misread = 0
    var missing: [Run] = []
    var extra: [Run] = []
    /// Runs that are missing in one place and extra in another: text in the wrong place.
    var moved: [Run] = []
    /// Heading words of the truth that the text has as body text.
    var headingsMissing: [Run] = []
    /// Body words of the truth that the text has as a heading.
    var headingsExtra: [Run] = []
    /// Label words of the truth that are no label of their page (labels have no order: compared as a
    /// multiset of words per page).
    var labelsMissing: [Run] = []
    /// Label words of the text that the truth has no label for on that page.
    var labelsExtra: [Run] = []

    var recall: Double { truthWords == 0 ? 1 : Double(matched) / Double(truthWords) }
    var precision: Double { actualWords == 0 ? 1 : Double(matched) / Double(actualWords) }
    var isPerfect: Bool {
        matched == truthWords && matched == actualWords && headingsMissing.isEmpty && headingsExtra.isEmpty && labelsMissing.isEmpty && labelsExtra.isEmpty
    }

    var summary: String {
        func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(1))) }
        return "words \(matched)/\(truthWords) (\(misread) misread by OCR) recall \(percent(recall)) precision \(percent(precision)), "
            + "missing runs \(missing.count), extra runs \(extra.count), moved \(moved.count), "
            + "headings missing \(headingsMissing.count) extra \(headingsExtra.count), "
            + "labels missing \(labelsMissing.count) extra \(labelsExtra.count)"
    }
}

enum PdfTruthScorer {
    /// Lowercase words without diacritics. Hyphens join ("Schatten-horn" is "schattenhorn"), so a
    /// word a line break cut counts as right whether the hyphen stays or not.
    static func words(of text: String) -> [String] {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        let joined = String(folded.filter { !"-\u{2010}\u{2011}\u{00AD}".contains($0) })
        return joined.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }

    /// A word of the flow: its page and whether it is a heading word.
    struct Word {
        var word: String
        var page: Int
        var isHeading: Bool
        /// A word the PDF has only as pixels: OCR may misread a few letters of it.
        var isImageText = false
    }

    /// Letters an OCR word may differ in from the truth.
    static func tolerance(forLength length: Int) -> Int {
        switch length {
        case ..<3: 0
        case 3..<6: 1
        case 6..<10: 2
        default: 3
        }
    }

    /// The words of `text` on the pages the truth has, in the text's order.
    static func words(of text: AdventureText, pages: Set<Int>) -> [Word] {
        text.sections.flatMap(\.regions).filter { pages.contains($0.page) && !$0.isContinuation }.flatMap { region in
            words(of: region.text).map { Word(word: $0, page: region.page, isHeading: region.isTitle) }
        }
    }

    static func score(_ text: AdventureText, against truth: PdfPageTruth) -> PdfTruthScore {
        let expected = truth.pages.flatMap { page in
            page.blocks.filter { $0.kind != .label }.flatMap { block in
                words(of: block.text).map { Word(word: $0, page: page.number, isHeading: block.kind == .heading, isImageText: block.isImageText) }
            }
        }
        var result = score(words(of: text, pages: Set(truth.pages.map(\.number))), against: expected)
        for page in truth.pages {
            let expectedLabels = page.blocks.filter { $0.kind == .label }.flatMap { words(of: $0.text) }
            let actualLabels = text.labels.filter { $0.page == page.number }.flatMap { words(of: $0.text) }
            let difference = multisetDifference(expectedLabels, actualLabels)
            result.labelsMissing += difference.missing.map { PdfTruthScore.Run(page: page.number, text: $0) }
            result.labelsExtra += difference.extra.map { PdfTruthScore.Run(page: page.number, text: $0) }
        }
        return result
    }

    /// The words only `expected` has and those only `actual` has, counting repeats.
    static func multisetDifference(_ expected: [String], _ actual: [String]) -> (missing: [String], extra: [String]) {
        var counts: [String: Int] = [:]
        for word in expected { counts[word, default: 0] += 1 }
        for word in actual { counts[word, default: 0] -= 1 }
        let missing = expected.filter { word in
            guard let count = counts[word], count > 0 else { return false }
            counts[word] = count - 1
            return true
        }
        let extra = actual.filter { word in
            guard let count = counts[word], count < 0 else { return false }
            counts[word] = count + 1
            return true
        }
        return (missing, extra)
    }

    /// Words in order, and headings by word: which words are heading words, not how the lines of a
    /// heading are grouped ("Dungeon" and "2GO" on two lines are the heading "Dungeon 2GO").
    static func score(_ actual: [Word], against expected: [Word]) -> PdfTruthScore {
        var score = PdfTruthScore(truthWords: expected.count, actualWords: actual.count)
        var pairs = PdfTokenAlignment.pairs(expected.map(\.word), actual.map(\.word))
        let misread = misreadPairs(expected, actual, exact: pairs)
        score.misread = misread.count
        pairs = (pairs + misread).sorted { $0.0 < $1.0 }
        score.matched = pairs.count
        var expectedMatched = [Bool](repeating: false, count: expected.count)
        var actualMatched = [Bool](repeating: false, count: actual.count)
        var shouldBeHeading = [Bool](repeating: false, count: expected.count)
        var shouldBeBody = [Bool](repeating: false, count: expected.count)
        for (first, second) in pairs {
            expectedMatched[first] = true
            actualMatched[second] = true
            if expected[first].isHeading, !actual[second].isHeading { shouldBeHeading[first] = true }
            if !expected[first].isHeading, actual[second].isHeading { shouldBeBody[first] = true }
        }
        score.missing = runs(of: expected, matched: expectedMatched)
        score.extra = runs(of: actual, matched: actualMatched)
        let extraTexts = Set(score.extra.map(\.text))
        score.moved = score.missing.filter { extraTexts.contains($0.text) }
        score.headingsMissing = runs(of: expected, matched: shouldBeHeading.map { !$0 })
        score.headingsExtra = runs(of: expected, matched: shouldBeBody.map { !$0 })
        return score
    }

    /// Between two exact matches, the unmatched OCR words of the truth paired with unmatched words of
    /// the text that are spelt nearly the same, in order.
    private static func misreadPairs(_ expected: [Word], _ actual: [Word], exact: [(Int, Int)]) -> [(Int, Int)] {
        var result: [(Int, Int)] = []
        let bounds = [(-1, -1)] + exact + [(expected.count, actual.count)]
        for (start, end) in zip(bounds, bounds.dropFirst()) {
            let rangeA = (start.0 + 1)..<end.0
            let rangeB = (start.1 + 1)..<end.1
            guard !rangeA.isEmpty, !rangeB.isEmpty, rangeA.count * rangeB.count <= 250_000,
                  rangeA.contains(where: { expected[$0].isImageText }) else { continue }
            func fits(_ a: Int, _ b: Int) -> Bool {
                let first = expected[a], second = actual[b]
                guard first.isImageText else { return false }
                let distance = AdventureEvaluator.editDistance(Array(first.word), Array(second.word))
                return distance <= tolerance(forLength: first.word.count)
            }
            let n = rangeA.count, m = rangeB.count
            var table = [[Int32]](repeating: [Int32](repeating: 0, count: m + 1), count: n + 1)
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    table[i][j] = fits(rangeA.lowerBound + i, rangeB.lowerBound + j) ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
                }
            }
            var i = 0, j = 0
            while i < n, j < m {
                if fits(rangeA.lowerBound + i, rangeB.lowerBound + j), table[i][j] == table[i + 1][j + 1] + 1 {
                    result.append((rangeA.lowerBound + i, rangeB.lowerBound + j))
                    i += 1
                    j += 1
                } else if table[i + 1][j] >= table[i][j + 1] {
                    i += 1
                } else {
                    j += 1
                }
            }
        }
        return result
    }

    private static func runs(of words: [Word], matched: [Bool]) -> [PdfTruthScore.Run] {
        var result: [PdfTruthScore.Run] = []
        var current: [String] = []
        var page = 0
        for (index, entry) in words.enumerated() {
            if matched[index] {
                if !current.isEmpty { result.append(PdfTruthScore.Run(page: page, text: current.joined(separator: " "))) }
                current = []
            } else {
                if current.isEmpty { page = entry.page }
                current.append(entry.word)
            }
        }
        if !current.isEmpty { result.append(PdfTruthScore.Run(page: page, text: current.joined(separator: " "))) }
        return result
    }
}

/// The longest common subsequence of two word lists, found as a patience diff: words that are unique
/// in both anchor the alignment, the gaps between them are aligned the same way, and small gaps without
/// such words by dynamic programming. Fast for long documents that mostly agree.
enum PdfTokenAlignment {
    /// Gaps up to this many cells are aligned exactly.
    static let exactCellLimit = 4_000_000

    static func pairs(_ first: [String], _ second: [String]) -> [(Int, Int)] {
        var result: [(Int, Int)] = []
        align(first, 0..<first.count, second, 0..<second.count, into: &result)
        return result.sorted { $0.0 < $1.0 }
    }

    private static func align(_ a: [String], _ rangeA: Range<Int>, _ b: [String], _ rangeB: Range<Int>, into result: inout [(Int, Int)]) {
        var lowA = rangeA.lowerBound, lowB = rangeB.lowerBound
        var highA = rangeA.upperBound, highB = rangeB.upperBound
        while lowA < highA, lowB < highB, a[lowA] == b[lowB] {
            result.append((lowA, lowB))
            lowA += 1
            lowB += 1
        }
        while lowA < highA, lowB < highB, a[highA - 1] == b[highB - 1] {
            result.append((highA - 1, highB - 1))
            highA -= 1
            highB -= 1
        }
        guard lowA < highA, lowB < highB else { return }

        let anchors = uniqueAnchors(a, lowA..<highA, b, lowB..<highB)
        if anchors.isEmpty {
            if (highA - lowA) * (highB - lowB) <= exactCellLimit {
                result += exact(a, lowA..<highA, b, lowB..<highB)
            }
            return
        }
        var previousA = lowA, previousB = lowB
        for (indexA, indexB) in anchors {
            align(a, previousA..<indexA, b, previousB..<indexB, into: &result)
            result.append((indexA, indexB))
            previousA = indexA + 1
            previousB = indexB + 1
        }
        align(a, previousA..<highA, b, previousB..<highB, into: &result)
    }

    /// Words that occur once in each range, as the longest chain that is in order in both.
    private static func uniqueAnchors(_ a: [String], _ rangeA: Range<Int>, _ b: [String], _ rangeB: Range<Int>) -> [(Int, Int)] {
        var countA: [String: Int] = [:], countB: [String: Int] = [:]
        var positionA: [String: Int] = [:], positionB: [String: Int] = [:]
        for index in rangeA { countA[a[index], default: 0] += 1; positionA[a[index]] = index }
        for index in rangeB { countB[b[index], default: 0] += 1; positionB[b[index]] = index }
        let candidates = rangeA.compactMap { index -> (Int, Int)? in
            let word = a[index]
            guard countA[word] == 1, countB[word] == 1, let other = positionB[word] else { return nil }
            return (index, other)
        }
        // Longest increasing subsequence of the second positions (patience sorting).
        var tails: [Int] = []
        var previous = [Int](repeating: -1, count: candidates.count)
        for (index, candidate) in candidates.enumerated() {
            var low = 0, high = tails.count
            while low < high {
                let middle = (low + high) / 2
                if candidates[tails[middle]].1 < candidate.1 { low = middle + 1 } else { high = middle }
            }
            if low > 0 { previous[index] = tails[low - 1] }
            if low == tails.count { tails.append(index) } else { tails[low] = index }
        }
        var chain: [(Int, Int)] = []
        var index = tails.last ?? -1
        while index >= 0 {
            chain.append(candidates[index])
            index = previous[index]
        }
        return chain.reversed()
    }

    private static func exact(_ a: [String], _ rangeA: Range<Int>, _ b: [String], _ rangeB: Range<Int>) -> [(Int, Int)] {
        let n = rangeA.count, m = rangeB.count
        var table = [[Int32]](repeating: [Int32](repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                table[i][j] = a[rangeA.lowerBound + i] == b[rangeB.lowerBound + j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var pairs: [(Int, Int)] = []
        var i = 0, j = 0
        while i < n, j < m {
            if a[rangeA.lowerBound + i] == b[rangeB.lowerBound + j] {
                pairs.append((rangeA.lowerBound + i, rangeB.lowerBound + j))
                i += 1
                j += 1
            } else if table[i + 1][j] >= table[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return pairs
    }
}

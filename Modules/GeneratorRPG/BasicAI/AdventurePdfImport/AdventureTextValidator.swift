// @copyright André Trettin

import Foundation
import NaturalLanguage

/// A title and the text under it. `title` is empty for text before the first title and for a
/// title that is drawn as a picture (`titlePictures` tells where).
public struct AdventureTextSection: Sendable, Equatable {
    public internal(set) var title: String
    public internal(set) var content: String
    public internal(set) var firstPage: Int
    public internal(set) var lastPage: Int
    /// Pictures that hold (part of) the title. Reading them is a later step.
    public internal(set) var titlePictures: [AdventureTitlePicture] = []
    /// Where the title and the paragraphs are on the pages, one place for each block. It tells which
    /// section a picture of the page belongs to.
    public internal(set) var regions: [AdventureTextRegion] = []
}

/// A place of the text on a page. PDF coordinates: the origin is at the bottom left.
public struct AdventureTextRegion: Sendable, Equatable {
    public internal(set) var page: Int
    public internal(set) var bounds: CGRect
    /// The text of the block; empty for a title that is drawn as a picture.
    public internal(set) var text: String
    public internal(set) var isTitle: Bool
    /// The place of a part that a column or page break cut off a paragraph and that was joined to it: the words of the part
    /// are in the text of the region where the paragraph starts, so the text of this one only tells what it marks.
    public internal(set) var isContinuation = false
}

public struct AdventureTitlePicture: Sendable, Equatable {
    public internal(set) var page: Int
    public internal(set) var bounds: CGRect
}

/// What is wrong with the text of a PDF, or with one page of it.
public enum AdventureTextIssue: Sendable, Hashable {
    /// The page has no text layer: a scan. Needs OCR.
    case noTextLayer
    /// The page text is full of characters of a symbol font or without Unicode value: the font
    /// encoding of the PDF is broken.
    case garbledEncoding
    /// PDFKit's page text has letters that no line has: text that was lost while reading the layout.
    case lostText
    /// Words are cut into single letters.
    case fragmentedWords
    /// Many paragraphs stop in mid-sentence and the next one starts a new sentence: the reading
    /// order probably mixes the columns up.
    case brokenFlow
    /// The text is no clear language: probably not running text (tables, a character sheet), or
    /// garbled.
    case languageUnclear
    /// Titles are pictures; their text is not in the PDF.
    case pictureTitles
    /// The PDF stores the page in another order than the reading order found. Only a hint.
    case orderDiffersFromPdf
}

public struct AdventureTextPageReport: Sendable, Equatable {
    public internal(set) var number: Int
    /// Letters and digits in PDFKit's page text.
    public internal(set) var letters: Int
    /// Share of those letters that came through the layout reading (1 = nothing lost).
    public internal(set) var recall: Double
    /// Share of the letters that is in the lines but not in the text, as it is not content
    /// (page numbers, running headers).
    public internal(set) var droppedShare: Double
    public internal(set) var parts: Int
    public internal(set) var orderAgreement: Double
    public internal(set) var issues: Set<AdventureTextIssue>
}

public struct AdventureTextReport: Sendable, Equatable {
    public internal(set) var pages: [AdventureTextPageReport]
    /// Issues of the whole text.
    public internal(set) var issues: Set<AdventureTextIssue>
    /// The language code the text is written in (`de`, `en`), if clear.
    public internal(set) var language: String?
    public internal(set) var languageConfidence: Double
    /// Lines the PDF repeats on its pages and that were left out ("Seite 4", a running header).
    public internal(set) var removedRunningLines: [String]
    public internal(set) var continuedParagraphs: Int
    public internal(set) var pictureTitleCount: Int
    /// Titles the PDF has no text for (pictures, outlines) that were read from the rendered page.
    public internal(set) var imageTitleCount: Int = 0
    /// Lines of body text the PDF has no text for (stat blocks, tables drawn as outlines) that were
    /// read from the rendered page.
    public internal(set) var imageTextLineCount: Int = 0

    /// All issues that keep the text from being used: it must be read another way (OCR), or the
    /// user must check it.
    public var blockingIssues: Set<AdventureTextIssue> {
        let blocking: Set<AdventureTextIssue> = [.noTextLayer, .garbledEncoding, .lostText, .brokenFlow]
        // A single page without text is a cover, a map or a blank page: only when most pages
        // have none (the document issue) is the PDF a scan.
        let pageIssues = pages.reduce(into: Set<AdventureTextIssue>()) { $0.formUnion($1.issues) }.subtracting([.noTextLayer])
        return issues.union(pageIssues).intersection(blocking)
    }

    /// The numbers of the pages that have no text layer: pictures to read with OCR.
    public var pagesWithoutText: [Int] {
        pages.filter { $0.issues.contains(.noTextLayer) }.map(\.number)
    }

    public var isUsable: Bool { blockingIssues.isEmpty }
}

/// Checks the text read from a PDF before anything is made of it. The text is never changed here:
/// the checks only say what is wrong.
enum AdventureTextValidator {

    /// Letters the layout reading may miss before a page counts as having lost text.
    static let minimumRecall = 0.97
    /// Share of unreadable characters of a page that marks its encoding as broken.
    static let maximumUnreadableShare = 0.02
    /// A page with fewer letters than this has no text layer.
    static let minimumLettersPerPage = 25
    /// Share of paragraphs that stop in the middle of a sentence before the flow counts as broken.
    static let maximumBrokenFlowShare = 0.25
    /// Share of one-letter words before words count as cut into letters.
    static let maximumSingleLetterShare = 0.05
    /// The same limit the language of the items is chosen with (`PdfDocumentLanguage`), so a text is "unclear" for both or for neither.
    static let minimumLanguageConfidence = PdfDocumentLanguage.minimumConfidence

    static func report(for assembly: AdventureAssembly, sections: [AdventureTextSection]) -> AdventureTextReport {
        let pages = assembly.pages.map(pageReport)
        var issues: Set<AdventureTextIssue> = []

        let text = sections.map { $0.title + "\n" + $0.content }.joined(separator: "\n")

        // Most pages without a text layer: the whole document is a scan.
        if !pages.isEmpty, pages.count(where: { $0.issues.contains(.noTextLayer) }) * 2 >= pages.count {
            issues.insert(.noTextLayer)
        }
        let paragraphs = assembly.blocks.filter { $0.kind == .paragraph }
        if paragraphs.count >= 4, brokenFlowShare(of: assembly.blocks) > maximumBrokenFlowShare {
            issues.insert(.brokenFlow)
        }
        if singleLetterShare(of: text) > maximumSingleLetterShare {
            issues.insert(.fragmentedWords)
        }
        let pictureTitles = assembly.pages.reduce(0) { $0 + $1.pictureTitleCount }
        if pictureTitles > 0 { issues.insert(.pictureTitles) }

        var language: String?
        var confidence = 0.0
        if text.count >= 300 {
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(text)
            if let best = recognizer.languageHypotheses(withMaximum: 1).first {
                confidence = best.value
                if best.value >= minimumLanguageConfidence {
                    language = best.key.rawValue
                } else {
                    issues.insert(.languageUnclear)
                }
            }
        }

        return AdventureTextReport(
            pages: pages,
            issues: issues,
            language: language,
            languageConfidence: confidence,
            removedRunningLines: assembly.removedRunningLines,
            continuedParagraphs: assembly.continuedParagraphs,
            pictureTitleCount: pictureTitles
        )
    }

    // MARK: - One page

    static func pageReport(_ counts: AdventurePageCounts) -> AdventureTextPageReport {
        var issues: Set<AdventureTextIssue> = []
        let rawTotal = counts.rawLetters.values.reduce(0, +)
        let lineTotal = counts.lineLetters.values.reduce(0, +)

        // Letters of the page text that no line has, counted per letter so that extra letters
        // elsewhere cannot hide a loss.
        var missing = 0
        for (character, count) in counts.rawLetters {
            missing += max(0, count - counts.lineLetters[character, default: 0])
        }
        let recall = rawTotal == 0 ? 1 : 1 - Double(missing) / Double(rawTotal)

        if rawTotal < minimumLettersPerPage {
            issues.insert(.noTextLayer)
        } else if recall < minimumRecall {
            issues.insert(.lostText)
        }
        if counts.characters > 0, Double(counts.unreadableCharacters) / Double(counts.characters) > maximumUnreadableShare {
            issues.insert(.garbledEncoding)
        }
        if counts.pictureTitleCount > 0 { issues.insert(.pictureTitles) }
        if counts.orderAgreement < 0.9 { issues.insert(.orderDiffersFromPdf) }

        return AdventureTextPageReport(
            number: counts.number,
            letters: rawTotal,
            recall: recall,
            droppedShare: lineTotal == 0 ? 0 : Double(counts.droppedLetters) / Double(lineTotal),
            parts: counts.partCount,
            orderAgreement: counts.orderAgreement,
            issues: issues
        )
    }

    // MARK: - Flow

    /// Share of the paragraphs that stop in mid-sentence (no end of sentence, not before a title)
    /// although the next paragraph does not continue them. After the joining of cut paragraphs,
    /// those are places where the reading order jumped.
    static func brokenFlowShare(of blocks: [AdventureTextBlock]) -> Double {
        let paragraphs = blocks.count { $0.kind == .paragraph && isProse($0.text) }
        return paragraphs == 0 ? 0 : Double(brokenFlowPairs(of: blocks).count) / Double(paragraphs)
    }

    /// The paragraphs of running text that stop in mid-sentence, with the paragraph that follows.
    /// Short paragraphs (credits, table cells, a stat line) are no running text and do not count.
    static func brokenFlowPairs(of blocks: [AdventureTextBlock]) -> [(paragraph: String, next: String)] {
        var pairs: [(String, String)] = []
        for (block, next) in zip(blocks, blocks.dropFirst()) where block.kind == .paragraph && next.kind == .paragraph {
            guard isProse(block.text), isProse(next.text) else { continue }
            if !AdventureTextCleaner.endsSentence(block.text), !AdventureTextCleaner.startsLowercase(next.text) {
                pairs.append((block.text, next.text))
            }
        }
        return pairs
    }

    /// Running text: at least this many words.
    static let minimumProseWords = 8
    /// Share of the words that have a letter in them: number tables and stat lines have fewer.
    static let minimumProseLetterShare = 0.8

    private static func isProse(_ text: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard words.count >= minimumProseWords else { return false }
        let withLetters = words.count { word in word.contains { $0.isLetter } && !word.contains { $0.isNumber } }
        return Double(withLetters) / Double(words.count) >= minimumProseLetterShare
    }

    /// Share of words that are one letter long (without the "z." of an abbreviation, which has a
    /// dot): words cut into letters make many of them.
    static func singleLetterShare(of text: String) -> Double {
        var words = 0
        var single = 0
        for token in text.split(whereSeparator: \.isWhitespace) {
            guard token.contains(where: \.isLetter) else { continue }
            words += 1
            let letters = token.filter { $0.isLetter }
            if letters.count == 1, token.count == 1 || !token.hasSuffix(".") {
                single += 1
            }
        }
        return words < 50 ? 0 : Double(single) / Double(words)
    }
}

// MARK: - Sections

enum AdventureTextSections {
    /// The blocks as sections: a title and the paragraphs under it. A title directly followed by
    /// another title ("Der Turm", "Eingang") gives "Der Turm – Eingang".
    static func sections(from blocks: [AdventureTextBlock]) -> [AdventureTextSection] {
        var sections: [AdventureTextSection] = []
        func isEmptyTitle(_ section: AdventureTextSection) -> Bool {
            section.content.isEmpty && (!section.title.isEmpty || !section.titlePictures.isEmpty)
        }
        for block in blocks {
            switch block.kind {
            case .heading, .pictureHeading:
                let picture = block.kind == .pictureHeading ? [AdventureTitlePicture(page: block.page, bounds: block.bounds)] : []
                let region = AdventureTextRegion(page: block.page, bounds: block.bounds, text: block.text, isTitle: true)
                if var last = sections.last, isEmptyTitle(last) {
                    last.title = [last.title, block.text].filter { !$0.isEmpty }.joined(separator: " – ")
                    last.titlePictures += picture
                    last.regions.append(region)
                    last.lastPage = block.page
                    sections[sections.count - 1] = last
                } else {
                    sections.append(AdventureTextSection(title: block.text, content: "", firstPage: block.page, lastPage: block.page, titlePictures: picture, regions: [region]))
                }
            case .paragraph:
                // The parts a column or page break cut off have a place of their own, so each is marked.
                let regions = [AdventureTextRegion(page: block.page, bounds: block.bounds, text: block.text, isTitle: false)]
                    + block.continuations.map { AdventureTextRegion(page: $0.page, bounds: $0.bounds, text: $0.text, isTitle: false, isContinuation: true) }
                let lastPage = max(block.page, block.continuations.map(\.page).max() ?? block.page)
                if sections.isEmpty {
                    sections.append(AdventureTextSection(title: "", content: block.text, firstPage: block.page, lastPage: lastPage, regions: regions))
                } else {
                    sections[sections.count - 1].content += (sections[sections.count - 1].content.isEmpty ? "" : "\n\n") + block.text
                    sections[sections.count - 1].lastPage = lastPage
                    sections[sections.count - 1].regions += regions
                }
            }
        }
        return sections
    }
}

// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import NaturalLanguage
import PDFKit

/// A page that is a picture of a page: a scanned or photographed book.
///
/// Such a file often has a hidden text layer from the scanner's OCR. Its body text can be fair, but headings, titles in
/// bars and table heads come out as noise, and the readers of tables, rules and stat blocks go by exactly those. So the
/// words of a scanned page are read with Vision instead. The hidden layer still gives the lone numbers Vision drops (the
/// rolls in the first column of a table).
enum PdfScannedPage {
    /// The page's text is all hidden: a picture with an OCR layer under it. A page that draws any text visibly is a digital
    /// page, and a page without any text is left to the readers of pictures. A page printed as a mosaic of picture tiles
    /// (`isTiled`) is a picture of a page too.
    static func isScanned(_ page: PDFPage) -> Bool {
        if isTiled(page) { return true }
        guard let reference = page.pageRef else { return false }
        let counts = TextCounts()
        guard let table = CGPDFOperatorTableCreate() else { return false }
        CGPDFOperatorTableSetCallback(table, "Tr") { scanner, info in
            var mode: CGPDFInteger = 0
            guard let info, CGPDFScannerPopInteger(scanner, &mode) else { return }
            Unmanaged<TextCounts>.fromOpaque(info).takeUnretainedValue().mode = mode
        }
        let show: CGPDFOperatorCallback = { _, info in
            guard let info else { return }
            let counts = Unmanaged<TextCounts>.fromOpaque(info).takeUnretainedValue()
            // Mode 3 draws neither fill nor stroke.
            if counts.mode == 3 { counts.hidden += 1 } else { counts.visible += 1 }
        }
        for name in ["Tj", "TJ", "'", "\""] { CGPDFOperatorTableSetCallback(table, name, show) }
        let stream = CGPDFContentStreamCreateWithPage(reference)
        let scanner = CGPDFScannerCreate(stream, table, Unmanaged.passUnretained(counts).toOpaque())
        CGPDFScannerScan(scanner)
        CGPDFScannerRelease(scanner)
        CGPDFContentStreamRelease(stream)
        CGPDFOperatorTableRelease(table)
        return counts.hidden > 0 && counts.visible == 0
    }

    /// A page whose print is cut into many small pictures, with next to no text of its own (a flattened export). The
    /// tiles are no pictures of anything.
    static func isTiled(_ page: PDFPage) -> Bool {
        let size = PdfPageImage.bounds(of: page).size
        guard size.width > 0, size.height > 0 else { return false }
        let images = PdfPageImageFinder.images(on: page, number: 1).map(\.rect)
        guard isMosaic(images, pageSize: size) else { return false }
        return (page.string ?? "").split(whereSeparator: \.isWhitespace).count < maximumTiledWords
    }

    /// Whether `images` are tiles: many, each small, together most of the page.
    static func isMosaic(_ images: [CGRect], pageSize: CGSize) -> Bool {
        let page = pageSize.width * pageSize.height
        guard images.count >= minimumTiles, images.allSatisfy({ $0.width * $0.height <= page * maximumTileShare }) else { return false }
        return images.reduce(0) { $0 + $1.width * $1.height } >= page * minimumTiledShare
    }

    static let minimumTiles = 16
    static let maximumTileShare: CGFloat = 0.2
    static let minimumTiledShare: CGFloat = 0.7
    static let maximumTiledWords = 60

    private final class TextCounts {
        var mode: CGPDFInteger = 0
        var hidden = 0
        var visible = 0
    }

    /// The words of a scanned page, line by line from the top: what Vision reads from its picture, and the numbers of the
    /// hidden layer where Vision read nothing. The text and the table reader both read every page of a book, so the words
    /// of a page are kept. `PDFPage` is not `Sendable`: call this where the document lives.
    static func words(of page: PDFPage) async throws -> [PdfLayerWord] {
        if let kept = cache.object(forKey: page) { return kept.words }
        let bounds = PdfPageImage.bounds(of: page)
        guard let image = PdfPageImage.render(page, longSide: ocrSide) else { return [] }
        // Noisy as it is, the hidden layer tells which language the page is in. A tiled page has next to no text to tell it
        // by, and told a language Vision reads such a page upside down: it finds the language itself.
        let isTiled = isTiled(page)
        let language = isTiled ? nil : NLLanguageRecognizer.dominantLanguage(for: page.string ?? "").map { Locale.Language(identifier: $0.rawValue) }
        let lines = try await PdfTextRecognizer.wordLines(in: image, language: language)
        var words = words(of: lines, on: bounds)
        // The language correction drops a number that stands alone ("1" in the first row of a table): a second reading
        // without it adds those. On a tiled page that reading is upside down too.
        if !isTiled {
            let plain = try await PdfTextRecognizer.wordLines(in: image, language: language, correctsLanguage: false)
            words += missedNumbers(in: self.words(of: plain, on: bounds), besides: words)
        }
        words += missedNumbers(in: PdfLayerReader.words(of: page).words, besides: words)
        cache.setObject(Kept(words), forKey: page)
        return words
    }

    /// Vision's lines as words of a page with the bounds `bounds`. Vision knows no type size, so a line's height tells it;
    /// lines about as high as most of the page are body text of one size, or every other line would look like a heading.
    static func words(of lines: [PdfRecognizedWordLine], on bounds: CGRect) -> [PdfLayerWord] {
        func placed(_ rect: CGRect) -> CGRect {
            CGRect(
                x: bounds.minX + rect.minX * bounds.width, y: bounds.minY + rect.minY * bounds.height,
                width: rect.width * bounds.width, height: rect.height * bounds.height
            )
        }
        let read = lines.filter { line in
            guard line.confidence >= minimumConfidence else { return false }
            // The chapter tabs at the edge of a page stand upright: read sideways they are noise.
            let rect = placed(line.rect)
            return line.words.reduce(0) { $0 + $1.text.count } < 3 || rect.height <= rect.width
        }
        // A line of capitals has no descenders: its box is lower than that of the same type in mixed case.
        func height(of line: PdfRecognizedWordLine) -> CGFloat {
            let letters = line.words.flatMap(\.text).filter(\.isLetter)
            let isCapitals = letters.count >= 3 && !letters.contains(where: \.isLowercase)
            return placed(line.rect).height * (isCapitals ? capitalsFactor : 1)
        }
        let heights = read.map { placed($0.rect).height }.sorted()
        let body = heights.isEmpty ? 0 : heights[heights.count / 2]
        var result: [PdfLayerWord] = []
        for line in read.sorted(by: { ($0.rect.maxY, $1.rect.minX) > ($1.rect.maxY, $0.rect.minX) }) {
            let height = height(of: line)
            let isBody = height >= body * bodyHeights.lowerBound && height <= body * bodyHeights.upperBound
            let size = (isBody ? body : height) / heightPerSize
            for word in line.words {
                // Vision reads the border of a table as a bar before or after its first word.
                let text = word.text.trimmingCharacters(in: CharacterSet(charactersIn: "|"))
                guard !text.isEmpty else { continue }
                result.append(PdfLayerWord(text: text, rect: placed(word.rect), continuation: nil, fontSize: size, isBold: false, isItalic: false, fontName: ""))
            }
        }
        return withoutBadges(result, bodySize: body / heightPerSize, maximumGap: bounds.width * badgeGap)
    }

    /// `words` without the short tags a title bar carries at its end (a monster's class and level, "SPÄ5"): read as a
    /// heading of its own, such a tag would take over the values below the title.
    static func withoutBadges(_ words: [PdfLayerWord], bodySize: CGFloat, maximumGap: CGFloat) -> [PdfLayerWord] {
        func isCapitals(_ text: String) -> Bool { text.contains(where: \.isLetter) && !text.contains(where: \.isLowercase) }
        let titles = words.filter { $0.fontSize >= bodySize * titleSize && isCapitals($0.text) && $0.text.count >= 4 }
        return words.filter { word in
            guard badgeLetters.contains(word.text.count), isCapitals(word.text), word.fontSize >= bodySize * titleSize else { return true }
            return !titles.contains { title in
                let gap = word.rect.minX - title.rect.maxX
                return word.fontSize <= title.fontSize * badgeSize && abs(title.rect.midY - word.rect.midY) <= title.rect.height * 0.5
                    && gap > word.rect.height && gap <= maximumGap
            }
        }
    }

    /// The numbers and ranges of `others` (the hidden layer, or another reading) that stand where `words` has no word.
    static func missedNumbers(in others: [PdfLayerWord], besides words: [PdfLayerWord]) -> [PdfLayerWord] {
        others.filter { word in
            guard word.text.wholeMatch(of: #/\d{1,3}(?:[-–—]\d{1,3})?/#) != nil else { return false }
            let middle = CGPoint(x: word.rect.midX, y: word.rect.midY)
            return !words.contains { $0.rect.insetBy(dx: -word.rect.height * 0.3, dy: -word.rect.height * 0.3).contains(middle) }
        }
    }

    static let ocrSide: CGFloat = 3000
    static let minimumConfidence: Float = 0.3
    /// A line box is about this much higher than its type.
    static let heightPerSize: CGFloat = 1.15
    /// Lines this high, compared with the middle one of the page, are body text.
    static let bodyHeights: ClosedRange<CGFloat> = 0.75...1.35
    static let capitalsFactor: CGFloat = 1.2
    /// A badge has this many characters, is set smaller than its title (at most this share of it) and stands at most
    /// this share of the page's width to the right of it; both are larger than the body text by `titleSize`.
    static let badgeLetters = 3...5
    static let badgeSize: CGFloat = 0.92
    static let badgeGap: CGFloat = 0.14
    static let titleSize: CGFloat = 1.3

    private final class Kept {
        let words: [PdfLayerWord]
        init(_ words: [PdfLayerWord]) { self.words = words }
    }

    /// `NSCache` is thread-safe and drops its entries when memory runs short.
    nonisolated(unsafe) private static let cache: NSCache<PDFPage, Kept> = {
        let cache = NSCache<PDFPage, Kept>()
        cache.countLimit = 400
        return cache
    }()
}

#endif

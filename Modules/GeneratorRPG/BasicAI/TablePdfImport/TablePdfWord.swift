// @copyright André Trettin

import CoreGraphics
import Foundation

/// One word of a PDF page with its place. PDF coordinates: the origin is at the bottom left.
///
/// A table has lost its grid in the text of the PDF (the text layer lists the cells in any order,
/// and PDFKit joins cells of one row into one line), so the table reader works on words and where
/// they stand.
struct TablePdfWord: Sendable, Equatable {
    var text: String
    var rect: CGRect
    var size: CGFloat
    var isBold: Bool

    var midX: CGFloat { rect.midX }
    var midY: CGFloat { rect.midY }
}

/// The words of one page.
struct TablePdfPageWords: Sendable, Equatable {
    var number: Int
    var size: CGSize
    var words: [TablePdfWord]
    /// The boxes and lines the page draws (the borders and bars of tables); a line has no width or height.
    var shapes: [CGRect] = []
}

extension TablePdfWord {
    /// A word a dash joins to its neighbours is one word: `11`, `-`, `13` and `11 –13` become `11-13`
    /// (a range of a die roll). Only numbers on one line, close together.
    static func joiningRanges(_ words: [TablePdfWord]) -> [TablePdfWord] {
        let dashes = Set<Character>("-–—−‑")
        func isNumber(_ word: TablePdfWord) -> Bool { word.text.count <= 3 && word.text.allSatisfy(\.isNumber) }
        func isDash(_ word: TablePdfWord) -> Bool { word.text.count == 1 && word.text.first.map(dashes.contains) == true }
        func isNear(_ left: TablePdfWord, _ right: TablePdfWord) -> Bool {
            abs(left.midY - right.midY) < min(left.rect.height, right.rect.height) * 0.5
                && right.rect.minX - left.rect.maxX < max(left.rect.height, right.rect.height) * 1.2
                && right.rect.minX >= left.rect.minX
        }
        // Sorted by line, then by x, so the neighbours of a dash are next to it.
        let ordered = words.sorted { first, second in
            abs(first.midY - second.midY) < min(first.rect.height, second.rect.height) * 0.5 ? first.rect.minX < second.rect.minX : first.midY > second.midY
        }
        var result: [TablePdfWord] = []
        var index = 0
        while index < ordered.count {
            let word = ordered[index]
            if isNumber(word), index + 2 < ordered.count, isDash(ordered[index + 1]), isNumber(ordered[index + 2]),
               isNear(word, ordered[index + 1]), isNear(ordered[index + 1], ordered[index + 2]) {
                result.append(join([word, ordered[index + 1], ordered[index + 2]], text: word.text + "-" + ordered[index + 2].text))
                index += 3
            } else if isNumber(word), index + 1 < ordered.count, isNear(word, ordered[index + 1]),
                      let range = ordered[index + 1].text.wholeMatch(of: #/[-–—−‑](\d{1,3})/#) {
                result.append(join([word, ordered[index + 1]], text: word.text + "-" + range.1))
                index += 2
            } else if index + 1 < ordered.count, isNear(word, ordered[index + 1]),
                      let range = word.text.wholeMatch(of: #/(\d{1,3})[-–—−‑]/#), isNumber(ordered[index + 1]) {
                result.append(join([word, ordered[index + 1]], text: range.1 + "-" + ordered[index + 1].text))
                index += 2
            } else {
                result.append(word)
                index += 1
            }
        }
        return result
    }

    private static func join(_ words: [TablePdfWord], text: String) -> TablePdfWord {
        TablePdfWord(
            text: text,
            rect: words.dropFirst().reduce(words[0].rect) { $0.union($1.rect) },
            size: words.map(\.size).max() ?? 0,
            isBold: words.allSatisfy(\.isBold)
        )
    }
}

#if !os(tvOS)

import PDFKit

/// Reads the words of a PDF page with their places.
enum TablePdfWordReader {
    /// The words of `page`, from its text layer. `PDFPage` is not `Sendable`: call this where the document lives.
    ///
    /// PDFKit gives some words a wrong place when the text layer of the page is damaged: the box of a word then
    /// covers the line it stands in, or stands high as a title. A box far wider than its characters keeps its left
    /// edge and gets the width of its characters; a box far taller than its type is left out.
    static func words(of page: PDFPage, number: Int) -> TablePdfPageWords {
        let size = page.bounds(for: .mediaBox).size
        var words: [TablePdfWord] = []
        if let string = page.string {
            for match in string.matches(of: #/\S+/#) {
                let text = String(match.output).replacingOccurrences(of: "\u{FFFC}", with: "")
                guard !text.isEmpty, let selection = page.selection(for: NSRange(match.range, in: string)) else { continue }
                var rect = selection.bounds(for: page)
                guard rect.width > 0, rect.height > 0, !rect.isInfinite, !rect.isNull else { continue }
                let font = fontInfo(of: selection)
                if font.size > 0 {
                    if rect.height > font.size * maximumHeightFactor { continue }
                    let plausible = CGFloat(text.count) * font.size * maximumCharacterWidthFactor + font.size
                    if rect.width > plausible { rect.size.width = CGFloat(text.count) * font.size * typicalCharacterWidthFactor }
                }
                words.append(TablePdfWord(text: text, rect: rect, size: font.size, isBold: font.isBold))
            }
        }
        let shapes = CharacterSheetDrawingReader.shapes(of: page).map(\.rect)
        return TablePdfPageWords(number: number, size: size, words: TablePdfWord.joiningRanges(words), shapes: shapes)
    }

    /// A box taller than this many times its type is no word of that line.
    static let maximumHeightFactor: CGFloat = 2
    /// A word is at most this wide per character, in sizes of its type (a wide capital is one size).
    static let maximumCharacterWidthFactor: CGFloat = 1
    static let typicalCharacterWidthFactor: CGFloat = 0.55

    /// `base` with the words of `lines` that the text layer has no word for. A line is the text layer's when
    /// words of the layer cover a third of it (the spaces between the words count as covered); the other lines are
    /// text the layer lost (or text the PDF draws as a picture) and are cut into words by their width.
    static func adding(_ lines: [AdventureLayoutLine], to base: TablePdfPageWords) -> TablePdfPageWords {
        var result = base
        for line in lines where line.bounds.width > 0 && line.bounds.height > 0 {
            let area = line.bounds.width * line.bounds.height
            let covered = base.words.reduce(CGFloat(0)) { sum, word in
                let shared = line.bounds.intersection(word.rect.insetBy(dx: -word.size * 0.25, dy: 0))
                return shared.isNull ? sum : sum + shared.width * shared.height
            }
            if covered / area >= coveredShare { continue }
            result.words += cut(line)
        }
        result.words = TablePdfWord.joiningRanges(result.words)
        return result
    }

    /// A line is the text layer's when this share of it lies in words of the layer.
    static let coveredShare: CGFloat = 0.35

    /// The lines Vision reads from the rendered page, as layout lines (their size is estimated from their height:
    /// a line of 8 pt type is about 9 pt high).
    static func recognizedLines(of page: PDFPage) async throws -> [AdventureLayoutLine] {
        let bounds = page.bounds(for: .mediaBox)
        guard let image = PdfPageImage.render(page, longSide: ocrSide) else { return [] }
        let lines = try await PdfTextRecognizer.lines(in: image, quality: .accurate)
        return lines.compactMap { line in
            guard line.confidence >= minimumOcrConfidence else { return nil }
            let rect = CGRect(
                x: bounds.minX + line.rect.minX * bounds.width,
                y: bounds.minY + line.rect.minY * bounds.height,
                width: line.rect.width * bounds.width,
                height: line.rect.height * bounds.height
            )
            return AdventureLayoutLine(text: line.text, bounds: rect, fontSize: rect.height / ocrHeightPerSize, isBold: false, isItalic: false)
        }
    }

    /// Longest side of the picture Vision reads, in pixels: small type in a table needs more than a title does.
    static let ocrSide: CGFloat = 3000
    static let minimumOcrConfidence: Float = 0.3
    static let ocrHeightPerSize: CGFloat = 1.15

    /// A line cut into words: each word gets the part of the line's width its characters take.
    static func cut(_ line: AdventureLayoutLine) -> [TablePdfWord] {
        let characters = Array(line.text)
        guard !characters.isEmpty, line.bounds.width > 0 else { return [] }
        let step = line.bounds.width / CGFloat(characters.count)
        var words: [TablePdfWord] = []
        var start: Int?
        for index in 0...characters.count {
            let isSpace = index == characters.count || characters[index].isWhitespace
            if !isSpace, start == nil { start = index }
            if isSpace, let first = start {
                let rect = CGRect(x: line.bounds.minX + step * CGFloat(first), y: line.bounds.minY, width: step * CGFloat(index - first), height: line.bounds.height)
                words.append(TablePdfWord(text: String(characters[first..<index]), rect: rect, size: line.fontSize, isBold: line.isBold))
                start = nil
            }
        }
        return words
    }

    private static func fontInfo(of selection: PDFSelection) -> (isBold: Bool, size: CGFloat) {
        guard let attributed = selection.attributedString, attributed.length > 0,
              let font = attributed.attributes(at: 0, effectiveRange: nil)[.font] as? NSObject,
              let name = font.value(forKey: "fontName") as? String
        else { return (false, 0) }
        let isBold = ["bold", "black", "heavy"].contains { name.localizedStandardContains($0) }
        return (isBold, CGFloat((font.value(forKey: "pointSize") as? Double) ?? 0))
    }
}

#endif

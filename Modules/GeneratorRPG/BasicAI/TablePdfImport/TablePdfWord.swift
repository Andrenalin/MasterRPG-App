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
    /// The numbers that stand in circles beside headings; they are no words of the text.
    var marks: [TablePdfMark] = []
    /// The words were recognized from the picture of a scanned page, which can miss some.
    var isRecognized = false

    /// A landscape page with an empty gutter in its middle shows two pages of a book side by side: their tables stand on
    /// the same lines and are read apart. Any other page is one half, itself. The places stay those of the whole page.
    func spreadHalves() -> [TablePdfPageWords] {
        guard size.width > size.height * 1.2 else { return [self] }
        let steps = stride(from: 0, through: size.width * 0.05, by: 2).flatMap { [size.width / 2 - $0, size.width / 2 + $0] }
        // Wide, as the inner margins of two pages are: the gap between two columns of a table is no gutter.
        let clearance = size.width * 0.015
        guard let gutter = steps.first(where: { x in !words.contains { $0.rect.minX < x + clearance && $0.rect.maxX > x - clearance } }),
              words.contains(where: { $0.midX < gutter }), words.contains(where: { $0.midX > gutter }) else { return [self] }
        return [true, false].map { isLeft in
            var half = self
            half.words = words.filter { ($0.midX < gutter) == isLeft }
            half.shapes = shapes.filter { ($0.midX < gutter) == isLeft }
            half.marks = marks.filter { ($0.rect.midX < gutter) == isLeft }
            return half
        }
    }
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
        // Sorted by line, then by x, so the neighbours of a dash are next to it. The lines are put together first: comparing
        // two words by whether they share a line is no order a sort can rely on.
        var lines: [[TablePdfWord]] = []
        for word in words.sorted(by: { ($0.midY, $1.rect.minX) > ($1.midY, $0.rect.minX) }) {
            if let first = lines.last?.first, abs(first.midY - word.midY) < min(first.rect.height, word.rect.height) * 0.5 {
                lines[lines.count - 1].append(word)
            } else {
                lines.append([word])
            }
        }
        let ordered = lines.flatMap { $0.sorted { $0.rect.minX < $1.rect.minX } }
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
        words(of: page, number: number, from: PdfLayerReader.words(of: page).words)
    }

    /// The words of `page` from `read`: the words of its text layer, or of a scanned page (`PdfScannedPage`).
    static func words(of page: PDFPage, number: Int, from read: [PdfLayerWord]) -> TablePdfPageWords {
        let size = PdfPageImage.bounds(of: page).size
        var words: [TablePdfWord] = []
        var marks: [TablePdfMark] = []
        for word in read {
            var rect = word.rect
            if word.fontSize > 0 {
                if rect.height > word.fontSize * maximumHeightFactor {
                    // A small number in a tall box can be the number of a circle beside a heading.
                    if word.text.count <= 2, let value = Int(word.text) { marks.append(TablePdfMark(value: value, rect: rect)) }
                    continue
                }
                let plausible = CGFloat(word.text.count) * word.fontSize * maximumCharacterWidthFactor + word.fontSize
                if rect.width > plausible { rect.size.width = CGFloat(word.text.count) * word.fontSize * typicalCharacterWidthFactor }
            }
            words += dieApart(TablePdfWord(text: word.text, rect: rect, size: word.fontSize, isBold: word.isBold))
        }
        let shapes = CharacterSheetDrawingReader.shapes(of: page).map(\.rect)
        return TablePdfPageWords(number: number, size: size, words: TablePdfWord.joiningRanges(words), shapes: shapes, marks: marks)
    }

    /// `word`, cut in two when it is a die glued to the label of a table ("2D20EB1:", "3D20MAGIC"): a header without a
    /// space in the text layer.
    static func dieApart(_ word: TablePdfWord) -> [TablePdfWord] {
        // Asked of every word of a book: only one that starts like a die is matched.
        guard let first = word.text.first, first.isNumber || "WwDd".contains(first),
              let match = word.text.wholeMatch(of: #/(\d{0,2}[WwDd](?:100|12|10|20|4|6|8))([A-Z]{1,3}\d?:|[A-Z]{4,})/#) else { return [word] }
        var die = word
        die.text = String(match.1)
        die.rect.size.width = word.rect.width * CGFloat(die.text.count) / CGFloat(word.text.count)
        var label = word
        label.text = String(match.2)
        label.rect.origin.x = die.rect.maxX
        label.rect.size.width = word.rect.maxX - die.rect.maxX
        return [die, label]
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
    @concurrent
    static func recognizedLines(of page: PDFPage) async throws -> [AdventureLayoutLine] {
        let bounds = PdfPageImage.bounds(of: page)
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
}

#endif

// @copyright André Trettin

import CoreGraphics
import Foundation

/// Text the PDF has no text for: a title set as a picture, a stat block or table drawn as outlines
/// (also what some layout programs make of display type). PDFKit does not see it, so it is read from
/// the page as it is shown: Vision reads the rendered page, and a line it finds where the text layer
/// has none is a candidate. A candidate that looks like a title becomes a heading, every other
/// candidate with readable text becomes a line of body text.
///
/// The decisions are pure functions of the recognized lines, so they are tested without Vision.
enum AdventureImageText {
    /// A line Vision read, in PDF page coordinates.
    struct Recognized: Sendable, Equatable {
        var text: String
        var bounds: CGRect
        var confidence: Float
    }

    /// What one page gave.
    struct PageResult: Sendable, Equatable {
        var number: Int
        var size: CGSize
        /// Lines the text layer has no line for.
        var uncovered: [Recognized]
        /// Heights of the lines the text layer has (the size of type that is not a title).
        var coveredHeights: [CGFloat]
    }

    // MARK: - Rules

    /// A recognized line is taken for what the text layer has when this share of its area lies
    /// inside one of the layer's lines.
    static let coveredShare: CGFloat = 0.35
    /// Least confidence of Vision.
    static let minimumConfidence: Float = 0.5
    /// A title has at least this many letters ("KÖR:", "EP:" and "10" of a stat block do not).
    static let minimumLetters = 4
    /// At least this share of the characters are letters.
    static let minimumLetterShare = 0.5
    static let maximumWords = 12
    /// A title that is not in capitals has at most this many words ("Der Pferch (A)"); more is a sentence.
    static let maximumMixedCaseWords = 6
    /// The lowest share of the page is the footer: the web address, the page number.
    static let footerShare: CGFloat = 0.04
    /// A title in capitals is this much higher than the body text (capitals have no ascenders or
    /// descenders, so they are lower than a title of the same size in mixed case).
    static let capitalsHeightFactor: CGFloat = 1.1
    /// A title in mixed case is this much higher than the body text.
    static let mixedHeightFactor: CGFloat = 1.6
    /// The size a title gets, as a least multiple of the body size: always a heading to the assembler.
    static let leastTitleFactor: CGFloat = 1.25

    /// The height of the body text as Vision measures it: the median of the lines the layer has, or,
    /// when the layer has none, of the lines found.
    static func bodyHeight(of results: [PageResult]) -> CGFloat? {
        let covered = results.flatMap(\.coveredHeights)
        if let median = median(of: covered) { return median }
        return median(of: results.flatMap(\.uncovered).map(\.bounds.height))
    }

    static func median(of values: [CGFloat]) -> CGFloat? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }

    /// Whether `line` is a title.
    static func isTitle(_ line: Recognized, bodyHeight: CGFloat, pageSize: CGSize) -> Bool {
        let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let letters = text.filter(\.isLetter)
        let characters = text.filter { !$0.isWhitespace }
        guard line.confidence >= minimumConfidence,
              letters.count >= minimumLetters,
              Double(letters.count) >= Double(characters.count) * minimumLetterShare,
              text.split(separator: " ").count <= maximumWords,
              line.bounds.minY >= pageSize.height * footerShare,
              !hasCapitalInsideWord(text) else { return false }
        let isCapitals = letters.allSatisfy(\.isUppercase)
        if !isCapitals {
            // A mixed-case title is short and has no sentence in it. Vision joins neighbouring lines
            // of a stat block into one tall "line" that is neither.
            guard text.split(separator: " ").count <= maximumMixedCaseWords,
                  !text.dropLast().contains(where: { ":;".contains($0) }) else { return false }
        }
        let factor = isCapitals ? capitalsHeightFactor : mixedHeightFactor
        return line.bounds.height >= bodyHeight * factor
    }

    /// Least confidence of a lone digit (a stat value that stands apart from its label): Vision is
    /// often wrong about a single character.
    static let minimumDigitConfidence: Float = 0.8
    /// A line in the footer is text, not a page number or address, with at least this many words and characters.
    static let minimumFooterWords = 3
    static let minimumFooterCharacters = 12
    /// A line this long that the page's own text has already is a duplicate, whatever its place.
    static let minimumDuplicateLetters = 6

    /// Whether `line` is body text the text layer lacks: readable, not in the footer and not the
    /// page's own text read a second time. `knownLetters` are the page's own letters, folded
    /// (`foldedLetters`).
    static func isText(_ line: Recognized, pageSize: CGSize, knownLetters: String) -> Bool {
        let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let characters = text.filter { $0.isLetter || $0.isNumber }
        if line.bounds.minY < pageSize.height * footerShare {
            // The footer holds the page number and the web address (which Vision reads differently
            // on every page, so no repeat tells it), but a cover may set a line of words there too.
            let lowered = text.lowercased()
            guard text.split(separator: " ").count >= minimumFooterWords, characters.count >= minimumFooterCharacters,
                  !lowered.contains("www"), !lowered.contains("http") else { return false }
        }
        if characters.count >= 2 {
            guard line.confidence >= minimumConfidence else { return false }
        } else {
            guard let only = characters.first, only.isNumber, line.confidence >= minimumDigitConfidence else { return false }
        }
        let folded = foldedLetters(text)
        return !(folded.count >= minimumDuplicateLetters && knownLetters.contains(folded))
    }

    /// Only the letters, lowercased and without diacritics: a text compared across Vision's reading
    /// and the PDF's own.
    static func foldedLetters(_ text: String) -> String {
        String(text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter(\.isLetter))
    }

    /// A capital after a lowercase letter inside a word ("wiRd"): the sign of text Vision could not
    /// read, not of a title.
    static func hasCapitalInsideWord(_ text: String) -> Bool {
        var previous: Character?
        for character in text {
            if let previous, previous.isLowercase, character.isUppercase { return true }
            previous = character
        }
        return false
    }

    /// The title as it is written: no bullet or asterisk in front.
    static func cleaned(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while let first = result.first, "*•·-–—".contains(first) {
            result.removeFirst()
            result = result.trimmingCharacters(in: .whitespaces)
        }
        return result
    }

    // MARK: - Merge

    /// Adds what `results` found to the layouts. A title becomes a line in a size and weight that
    /// make it a heading, and the picture that held it is removed from the layout's pictures (its text
    /// is known now). Any other readable line becomes a line of body text.
    ///
    /// - Returns: the layouts and how many titles and lines of body text were added.
    static func merged(
        _ layouts: [AdventurePageLayout],
        with results: [PageResult],
        bodyFontSize: CGFloat
    ) -> (layouts: [AdventurePageLayout], titleCount: Int, textLineCount: Int) {
        guard let bodyHeight = bodyHeight(of: results), bodyHeight > 0, bodyFontSize > 0 else { return (layouts, 0, 0) }
        let byNumber = Dictionary(results.map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })
        var titleCount = 0
        var textLineCount = 0
        let merged = layouts.map { layout -> AdventurePageLayout in
            guard let result = byNumber[layout.number] else { return layout }
            var page = layout
            let knownLetters = foldedLetters(layout.rawText)
            for line in result.uncovered {
                if isTitle(line, bodyHeight: bodyHeight, pageSize: layout.size) {
                    let size = bodyFontSize * max(leastTitleFactor, line.bounds.height / bodyHeight)
                    page.lines.append(AdventureLayoutLine(text: cleaned(line.text), bounds: line.bounds, fontSize: size, isBold: true, isItalic: false))
                    let center = CGPoint(x: line.bounds.midX, y: line.bounds.midY)
                    page.pictures.removeAll { $0.contains(center) }
                    titleCount += 1
                } else if isText(line, pageSize: layout.size, knownLetters: knownLetters) {
                    let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    page.lines.append(AdventureLayoutLine(text: text, bounds: line.bounds, fontSize: bodyFontSize, isBold: false, isItalic: false))
                    textLineCount += 1
                }
            }
            return page
        }
        return (merged, titleCount, textLineCount)
    }

    /// The lines of `recognized` (PDF page coordinates) that the text layer has no line for, and
    /// the heights of those it has.
    static func result(number: Int, size: CGSize, recognized: [Recognized], layerLines: [CGRect]) -> PageResult {
        var uncovered: [Recognized] = []
        var coveredHeights: [CGFloat] = []
        for line in recognized {
            let area = line.bounds.width * line.bounds.height
            guard area > 0 else { continue }
            let overlap = layerLines.map { rect -> CGFloat in
                let shared = line.bounds.intersection(rect)
                return shared.isNull ? 0 : shared.width * shared.height / area
            }.max() ?? 0
            if overlap >= coveredShare {
                coveredHeights.append(line.bounds.height)
            } else {
                uncovered.append(line)
            }
        }
        return PageResult(number: number, size: size, uncovered: uncovered, coveredHeights: coveredHeights)
    }
}

#if !os(tvOS)

import PDFKit

extension AdventureImageText {
    /// Longest side of the picture Vision reads, in pixels.
    static let recognitionSide: CGFloat = 1800
    /// Longest side of the picture the ink check looks at.
    static let inkSide: CGFloat = 900
    /// A page needs reading when this share of its area is dark outside the lines and pictures
    /// the text layer knows. A text page has almost none.
    static let minimumInkShare = 0.004
    /// A gray value below this is ink.
    static let darkLevel: UInt8 = 150

    /// Reads `page`. `nil` when the page needs no reading (nothing is drawn but what the text layer has).
    /// `PDFPage` is not `Sendable`: call it where the document lives.
    static func read(page: PDFPage, layout: AdventurePageLayout) async throws -> PageResult? {
        // A page with pictures in its lines is read whatever else it shows: that is where the
        // titles set as pictures are. Other pages only when they have ink the text layer does not
        // account for (outlines).
        guard !layout.pictures.isEmpty || inkShare(of: page, outside: layout.lines.map(\.bounds)) >= minimumInkShare,
              let image = PdfPageImage.render(page, longSide: recognitionSide) else { return nil }
        let bounds = page.bounds(for: .mediaBox)
        let lines = try await PdfTextRecognizer.lines(in: image, quality: .accurate)
        let recognized = lines.map { line in
            Recognized(
                text: line.text,
                bounds: CGRect(
                    x: bounds.minX + line.rect.minX * bounds.width,
                    y: bounds.minY + line.rect.minY * bounds.height,
                    width: line.rect.width * bounds.width,
                    height: line.rect.height * bounds.height
                ),
                confidence: line.confidence
            )
        }
        return result(number: layout.number, size: layout.size, recognized: recognized, layerLines: layout.lines.map(\.bounds))
    }

    /// The share of the page that is dark and not inside one of `known` (PDF coordinates).
    static func inkShare(of page: PDFPage, outside known: [CGRect]) -> Double {
        let bounds = page.bounds(for: .mediaBox)
        guard let image = PdfPageImage.render(page, longSide: inkSide) else { return 0 }
        let width = image.width
        let height = image.height
        var gray = [UInt8](repeating: 255, count: width * height)
        let drawn = gray.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn, bounds.width > 0, bounds.height > 0 else { return 0 }

        // Rows count from the top in the buffer, from the bottom on the page.
        var isKnown = [Bool](repeating: false, count: width * height)
        let scaleX = CGFloat(width) / bounds.width
        let scaleY = CGFloat(height) / bounds.height
        for rect in known {
            let minX = max(Int(((rect.minX - bounds.minX) * scaleX).rounded(.down)) - 1, 0)
            let maxX = min(Int(((rect.maxX - bounds.minX) * scaleX).rounded(.up)) + 1, width)
            let minRow = max(Int(((bounds.maxY - rect.maxY) * scaleY).rounded(.down)) - 1, 0)
            let maxRow = min(Int(((bounds.maxY - rect.minY) * scaleY).rounded(.up)) + 1, height)
            guard minX < maxX, minRow < maxRow else { continue }
            for row in minRow..<maxRow {
                for column in minX..<maxX { isKnown[row * width + column] = true }
            }
        }
        var ink = 0
        for index in gray.indices where gray[index] < darkLevel && !isKnown[index] { ink += 1 }
        return Double(ink) / Double(width * height)
    }
}

#endif

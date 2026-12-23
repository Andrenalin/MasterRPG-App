// @copyright André Trettin

import CoreGraphics
import Foundation

/// The second reading of what the first one got wrong: a display line on its own at a larger scale, and the values of stat
/// blocks Vision lost or was unsure of.
extension AdventureImageText {

    // MARK: - Display lines read again

    /// A line this much higher than the body text is display type (a heading) and is read again on its own.
    static let displayHeightFactor: CGFloat = 1.15
    /// A page has at most this many lines read again (a page of outlined stat blocks has many tall lines).
    static let maximumRereadLines = 12
    /// The crop of a line reaches this far past each of its edges: up and down by a share of its height…
    static let rereadVerticalPadding: CGFloat = 0.5
    /// …and to the right at least this many points or this share of its width, since Vision cuts a display line short at the end
    /// ("GÄSTEQUARTIERE" read "GASTEC"): the crop is clamped to the next column.
    static let rereadMinimumExtension: CGFloat = 40
    static let rereadExtensionShare: CGFloat = 0.6

    /// The crop (page coordinates) to read `line` again in, `nil` when it is the same as the line. `obstacles` are the boxes of what is
    /// beside it (the lines of the text layer, the pictures): the crop stops before one that stands to its right on the same height.
    static func rereadArea(for line: CGRect, page: CGRect, obstacles: [CGRect]) -> CGRect {
        let padding = max(2, line.height * rereadVerticalPadding)
        var right = line.maxX + max(rereadMinimumExtension, line.width * rereadExtensionShare)
        for obstacle in obstacles where obstacle.minX >= line.maxX - 1 && obstacle.maxY > line.minY && obstacle.minY < line.maxY {
            right = min(right, obstacle.minX - 2)
        }
        right = max(min(right, page.maxX), line.maxX)
        let area = CGRect(x: line.minX - 4, y: line.minY - padding, width: right - line.minX + 4, height: line.height + 2 * padding)
        return area.intersection(page)
    }

    /// The reading of `line` to keep: `second` (the crop alone, at a larger scale) when it covers the line, is sure enough, not much
    /// shorter, and has at least as many words of the text layer (`knownWords`) as the first. Vision reads a large line better
    /// on the whole page now and then ("ERSTE ETAGE", in the crop "ERSTE ETABE"), so the page's reading stays where it has more
    /// known words. The line keeps its place and height (the crop's box is tight around the letters, lower than a title is
    /// measured) and reaches as far right as the crop's reading does.
    static func betterReading(of line: Recognized, from second: Recognized, knownWords: Set<String>) -> Recognized {
        let shared = line.bounds.intersection(second.bounds)
        guard second.confidence >= minimumConfidence, !shared.isNull, shared.width * shared.height >= line.bounds.width * line.bounds.height * 0.5 else {
            return line
        }
        let first = foldedLetters(line.text).count
        let again = foldedLetters(second.text).count
        guard Double(again) >= Double(first) * 0.8 else { return line }
        let firstKnown = knownCount(line.text, knownWords)
        let secondKnown = knownCount(second.text, knownWords)
        // Better is: more known words, or more letters (the end the page's reading cut off), or the same letters with a diacritic
        // the page's reading lost ("MAGIERGEMACHER", "MAGIERGEMÄCHER"). Anything else is a different slip, and the page's reading stays
        // ("HINTERGRUND", in the crop "MINTERGRUND").
        let isBetter: Bool
        if secondKnown != firstKnown {
            isBetter = secondKnown > firstKnown
        } else if again != first {
            isBetter = again > first
        } else {
            isBetter = diacriticCount(second.text) > diacriticCount(line.text)
        }
        guard isBetter else { return line }
        var bounds = line.bounds
        bounds.size.width = max(bounds.width, second.bounds.maxX - bounds.minX)
        return Recognized(text: second.text, bounds: bounds, confidence: min(line.confidence, second.confidence))
    }

    /// How many letters of `text` carry a diacritic (ä, é; ß has none: it has no base letter to lose).
    private static func diacriticCount(_ text: String) -> Int {
        text.decomposedStringWithCanonicalMapping.unicodeScalars.filter { (0x300...0x36F).contains($0.value) }.count
    }

    /// The lines of `lines` whose middle lies on the height of `row` (and not left of it), as one line from left to right; `nil` when
    /// there is none.
    static func joinedRow(of lines: [Recognized], matching row: CGRect) -> Recognized? {
        let onRow = lines
            .filter { $0.bounds.midY >= row.minY && $0.bounds.midY <= row.maxY && $0.bounds.maxX > row.minX }
            .sorted { $0.bounds.minX < $1.bounds.minX }
        guard let first = onRow.first else { return nil }
        return Recognized(
            text: onRow.map { $0.text.trimmingCharacters(in: .whitespaces) }.joined(separator: " "),
            bounds: onRow.dropFirst().reduce(first.bounds) { $0.union($1.bounds) },
            confidence: onRow.map(\.confidence).min() ?? first.confidence
        )
    }

    // MARK: - Stat values read again

    /// A number that Vision is unsure of is read again when it is at least this sure ("15" of a stat block icon: 0.3 on the page,
    /// 1.0 in a crop of its own).
    static let minimumRereadDigitConfidence: Float = 0.2
    /// Pixels per point a number is read again at, the first that gives a sure number wins.
    static let valueScales: [CGFloat] = [3, 2.5, 3.5, 6]
    /// A crop for the value of a label reaches this far to the right.
    static let valueReach: CGFloat = 40
    /// A value needs at least this much room beside its label to be looked for.
    static let minimumValueRoom: CGFloat = 6
    /// The margin of a crop around a number, to the sides and up and down.
    static let valueMarginX: CGFloat = 20
    static let valueMarginY: CGFloat = 10
    /// The parts of the label's line that a crop for its value holds, from its right end back: Vision reads a lone value in the
    /// crop of one size and not in another, so each is tried.
    static let labelContexts: [CGFloat] = [26, 60]

    /// Whether the last word of `text` is a label of a stat block with a colon and no value after it ("ST: 2 BE:", "AU:").
    static func endsWithDanglingLabel(_ text: String) -> Bool {
        guard let last = text.split(separator: " ").last, last.hasSuffix(":") else { return false }
        return AdventureStatBlockRules.label(of: last) != nil
    }

    /// The value `text` reads as: a number, or a letter that old-style figures make of one ("o" for 0, "l" for 1; the type of a stat
    /// block has no lining figures). `nil` for anything else.
    static func statValue(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !trimmed.isEmpty else { return nil }
        switch trimmed {
        case "o", "O", "0": return "0"
        case "l", "I", "|", "ı", "1": return "1"
        default: break
        }
        let digits = trimmed.replacingOccurrences(of: ",", with: ".")
        let parts = digits.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              digits.count <= 5 else { return nil }
        return digits
    }

    /// `text` with the value after a stat label written as a number when Vision read it as the letter old-style figures make of one
    /// ("BE: o" for "BE: 0", "GH: l" for "GH: 1"). Only the word right after a label with a colon is changed.
    static func withStatFigures(_ text: String) -> String {
        var words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        for index in words.indices.dropFirst() where words[index].count == 1 {
            guard words[index - 1].hasSuffix(":"), AdventureStatBlockRules.label(of: Substring(words[index - 1])) != nil,
                  let value = statValue(from: words[index]) else { continue }
            words[index] = value
        }
        return words.joined(separator: " ")
    }

    /// The crop beside `label` (to the right, as far as `valueReach` or the next line on its height), `nil` with no room.
    static func valueArea(after label: CGRect, others: [CGRect], page: CGRect) -> CGRect? {
        var right = label.maxX + valueReach
        for other in others where other.minX >= label.maxX - 1 && other.maxY > label.minY && other.minY < label.maxY {
            right = min(right, other.minX)
        }
        right = min(right, page.maxX)
        guard right - label.maxX >= minimumValueRoom else { return nil }
        return CGRect(x: label.maxX - 1, y: label.minY - 3, width: right - label.maxX + 1, height: label.height + 6)
    }
}

#if !os(tvOS)

import CoreRPG
import PDFKit
import os.log

extension AdventureImageText {
    /// `recognized` with the display lines (the headings that the text layer lacks) read again each in its own crop. A page read as a
    /// whole at about two pixels a point cuts a line of heavy display type short or misreads a letter; the same line alone at 4.3
    /// pixels a point is read right.
    static func rereadDisplayLines(
        _ recognized: [Recognized], page: PDFPage, layout: AdventurePageLayout, knownWords: Set<String>
    ) async throws -> [Recognized] {
        let bounds = PdfPageImage.bounds(of: page)
        let first = result(number: layout.number, size: layout.size, recognized: recognized, layerLines: layout.lines.map(\.bounds))
        guard let body = bodyHeight(of: [first]), body > 0 else { return recognized }
        let pictureRegions = regions(of: layout)
        let candidates = first.uncovered.filter { line in
            line.bounds.height >= body * displayHeightFactor
                && foldedLetters(line.text).count >= minimumLetters
                && !isOn(line, pictures: pictureRegions)
        }.prefix(maximumRereadLines)
        guard !candidates.isEmpty else { return recognized }
        var updated = recognized
        for line in candidates {
            try Task.checkCancellation()
            let others = layout.lines.map(\.bounds) + pictureRegions
            let area = rereadArea(for: line.bounds, page: bounds, obstacles: others)
            let side = min(max(area.width, area.height) * regionPixelsPerPoint, maximumRegionSide)
            guard area.width > 0, area.height > 0, let picture = PdfPageImage.render(page, longSide: side, region: area) else { continue }
            let lines = try await PdfTextRecognizer.lines(in: picture, quality: .accurate).map { placed($0, in: area) }
            // The crop may show a sliver of the lines above and below, and Vision may split a display line in two: the readings on
            // the row of the line are put together from left to right.
            guard let again = joinedRow(of: lines, matching: line.bounds), let index = updated.firstIndex(of: line) else { continue }
            updated[index] = betterReading(of: line, from: again, knownWords: knownWords)
        }
        return updated
    }

    /// `recognized` with the values of the stat blocks of the pictures that Vision lost: a label with no value after it gets the
    /// value read from a crop that holds the label and the room beside it (Vision reads a lone "o" or digit only with something
    /// beside it), and a number Vision is unsure of is read again in a crop with room around it, at two scales.
    static func rereadStatValues(_ recognized: [Recognized], page: PDFPage, layout: AdventurePageLayout) async throws -> [Recognized] {
        let pictureRegions = regions(of: layout)
        guard !pictureRegions.isEmpty else { return recognized }
        let bounds = PdfPageImage.bounds(of: page)
        var updated = recognized
        var added: [Recognized] = []
        var rereads = 0
        for (index, line) in recognized.enumerated() where isOn(line, pictures: pictureRegions) {
            try Task.checkCancellation()
            guard rereads < maximumValueRereads else {
                Logger.generatorRPG.notice("Adventure image text: page \(layout.number) has more stat values than are read again")
                break
            }
            if endsWithDanglingLabel(line.text) || (line.confidence < minimumDigitConfidence && statValue(from: line.text) != nil) {
                rereads += 1
            }
            if endsWithDanglingLabel(line.text) {
                let others = recognized.filter { $0 != line }.map(\.bounds)
                guard let room = valueArea(after: line.bounds, others: others, page: bounds) else { continue }
                // The crop starts before the room, so the label is in it.
                for context in labelContexts {
                    let start = max(line.bounds.minX, line.bounds.maxX - context)
                    let area = CGRect(x: start, y: room.minY, width: room.maxX - start, height: room.height)
                    if let value = try await readValue(afterLabelIn: area, row: line.bounds, page: page) {
                        added.append(Recognized(text: value.text, bounds: value.bounds, confidence: 1))
                        break
                    }
                }
            } else if line.confidence < minimumDigitConfidence, line.confidence >= minimumRereadDigitConfidence,
                      statValue(from: line.text) != nil {
                let area = line.bounds.insetBy(dx: -valueMarginX, dy: -valueMarginY).intersection(bounds)
                if let value = try await readNumber(in: area, near: line.bounds, page: page) {
                    updated[index] = Recognized(text: value, bounds: line.bounds, confidence: 1)
                }
            }
        }
        return updated + added
    }

    /// The value after the label in the crop `area`: the crop is read at `valueScales`, and the first line on the row of the label
    /// whose last word is a value (`statValue(from:)`) and that has a word before it that is a label gives it.
    private static func readValue(afterLabelIn area: CGRect, row: CGRect, page: PDFPage) async throws -> (text: String, bounds: CGRect)? {
        for scale in valueScales {
            let side = min(max(area.width, area.height) * scale, maximumRegionSide)
            guard let picture = PdfPageImage.render(page, longSide: side, region: area) else { continue }
            let lines = try await PdfTextRecognizer.lines(in: picture, quality: .accurate, correctsLanguage: false).map { placed($0, in: area) }
            for line in lines where line.confidence >= minimumDigitConfidence && line.bounds.midY >= row.minY && line.bounds.midY <= row.maxY {
                let words = line.text.split(separator: " ")
                guard words.count >= 2, let last = words.last, endsWithDanglingLabel(words.dropLast().joined(separator: " ")),
                      let value = statValue(from: String(last)) else { continue }
                // The value stands where the last word of the line is: right of the label.
                let width = max(4, line.bounds.width * CGFloat(last.count) / CGFloat(max(1, line.text.count)))
                return (value, CGRect(x: line.bounds.maxX - width, y: line.bounds.minY, width: width, height: line.bounds.height))
            }
        }
        return nil
    }

    /// The number a crop of its own gives where Vision was unsure: the line of the crop that is a value and lies nearest to `line`.
    private static func readNumber(in area: CGRect, near line: CGRect, page: PDFPage) async throws -> String? {
        for scale in valueScales {
            let side = min(max(area.width, area.height) * scale, maximumRegionSide)
            guard let picture = PdfPageImage.render(page, longSide: side, region: area) else { continue }
            let lines = try await PdfTextRecognizer.lines(in: picture, quality: .accurate, correctsLanguage: false).map { placed($0, in: area) }
            let values = lines.filter { $0.confidence >= minimumDigitConfidence && statValue(from: $0.text) != nil }
            let nearest = values.min { abs($0.bounds.midX - line.midX) + abs($0.bounds.midY - line.midY) < abs($1.bounds.midX - line.midX) + abs($1.bounds.midY - line.midY) }
            if let nearest, abs(nearest.bounds.midX - line.midX) <= line.width + 4, let value = statValue(from: nearest.text) { return value }
        }
        return nil
    }
}

#endif

// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import ImageIO
import os.log
import PDFKit

/// Where the text of a sheet came from.
public enum CharacterSheetSource: String, Sendable, Equatable {
    /// The PDF's own text and the values of its form fields.
    case textLayer
    /// Vision read the pictures of the pages: a scan or a photo.
    case ocr
}

/// The label and value pairs of a sheet, read without a model.
public struct CharacterSheetGeometry: Sendable, Equatable {
    public let pairs: [CharacterSheetPair]
    public let source: CharacterSheetSource
    /// How many pieces of text (and filled form fields) were placed on the pages.
    public let pieceCount: Int
}

/// Reads the pieces of text of a character sheet with their place on the page and pairs labels
/// with values by position (`CharacterSheetPairing`): the filled fields of a PDF form, the text
/// of a PDF, or what Vision recognizes in a scan or a photo.
public enum CharacterSheetGeometryReader {
    /// A form page has at least this many filled fields.
    static let minimumFormFields = 3
    /// A page with fewer characters than this is a picture, unless it has form fields.
    static let minimumCharactersPerPage = 40
    /// The pages of a sheet that are read, from the first one.
    public static let pageLimit = 20

    /// The pairs of the first `pageLimit` pages. Reads off the caller's actor: nothing else may use the document meanwhile
    /// (PDFKit objects are not `Sendable`).
    /// - Parameter knownLabels: names a reference Character has (its entries): printed text with such a
    ///   name is a label, whatever its type. They add to what the reader knows, nothing depends on them.
    @concurrent
    public static func pairs(of document: PDFDocument, pageLimit: Int = CharacterSheetGeometryReader.pageLimit, knownLabels: [String] = []) async throws -> CharacterSheetGeometry {
        let known = Set(knownLabels.map { CharacterSheetPairVerifier.folded($0) }.filter { !$0.isEmpty })
        let count = min(max(pageLimit, 0), document.pageCount)
        var pairs: [CharacterSheetPair] = []
        var seenLabels: Set<String> = []
        var pieceCount = 0
        var textLayerPages = 0
        if document.pageCount > count {
            Logger(subsystem: "GeneratorRPG", category: "CharacterSheet")
                .notice("Character sheet: only the first \(count) of \(document.pageCount) pages are read")
        }

        // Each page on its own: a sheet can have a text layer on its front and a scan on its back.
        for index in 0..<count {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { continue }
            let widgets = widgetPieces(of: page)
            // A form printed as one picture: its labels are read from the picture.
            if widgets.count < minimumFormFields, let printed = try await CharacterSheetPictureForm.pairs(of: page, number: index + 1, knownLabels: known) {
                textLayerPages += 1
                pieceCount += printed.count
                append(printed, to: &pairs, seen: &seenLabels)
                continue
            }
            // A sheet set as ruled tables is read cell by cell.
            if widgets.count < minimumFormFields, let grid = gridPairs(of: page, number: index + 1) {
                textLayerPages += 1
                pieceCount += grid.count
                append(grid, to: &pairs, seen: &seenLabels)
                continue
            }
            let role: CharacterSheetPiece.Role = widgets.count >= minimumFormFields ? .label : .text
            let fields = widgets.count >= minimumFormFields ? fieldBoxes(of: page) : CharacterSheetDrawingReader.cells(of: page)
            let text = textPieces(
                of: page,
                role: role,
                columnEdges: role == .label ? fields.filter { $0.width >= 12 }.flatMap { [$0.minX, $0.maxX] } : [],
                valueBoxes: role == .text ? CharacterSheetValueBoxes.boxes(from: fields) : [],
                knownLabels: known,
                pageIndex: index
            )
            let characters = text.reduce(0) { $0 + $1.text.count }
            if characters >= minimumCharactersPerPage || !widgets.isEmpty
                || page.annotations.count(where: { $0.type == "Widget" }) >= minimumFormFields {
                textLayerPages += 1
                pieceCount += widgets.count + text.count
                append(CharacterSheetPairing.pairs(
                    of: text + widgets, page: index + 1, pageSize: PdfPageImage.bounds(of: page).size, fields: fields,
                    isForm: widgets.count >= minimumFormFields
                ), to: &pairs, seen: &seenLabels)
            } else {
                // No text layer: the page is a picture.
                guard let image = PdfPageImage.render(page) else { continue }
                let size = PdfPageImage.bounds(of: page).size
                let pieces = pieces(of: try await PdfTextRecognizer.lines(in: image), pageSize: size, knownLabels: known, pageIndex: index)
                pieceCount += pieces.count
                append(CharacterSheetPairing.pairs(of: pieces, page: index + 1, pageSize: size), to: &pairs, seen: &seenLabels)
            }
        }
        return CharacterSheetGeometry(pairs: pairs, source: textLayerPages > 0 ? .textLayer : .ocr, pieceCount: pieceCount)
    }

    /// The pairs of a photo or scan of a sheet.
    @concurrent
    public static func pairs(ofImageAt url: URL) async throws -> CharacterSheetGeometry {
        let lines = try await PdfTextRecognizer.lines(inImageAt: url)
        let size = pageSize(ofImageAt: url)
        let pieces = pieces(of: lines, pageSize: size)
        var pairs: [CharacterSheetPair] = []
        var seen: Set<String> = []
        append(CharacterSheetPairing.pairs(of: pieces, page: 1, pageSize: size), to: &pairs, seen: &seen)
        return CharacterSheetGeometry(pairs: pairs, source: .ocr, pieceCount: pieces.count)
    }


    /// A label with the same value is kept once per sheet (a page that repeats it), the first in
    /// reading order. Labels are written `Volk`, not `VOLK` (`CharacterSheetKeyCase`).
    private static func append(_ new: [CharacterSheetPair], to pairs: inout [CharacterSheetPair], seen: inout Set<String>) {
        for pair in new where !pair.table.isEmpty || seen.insert(CharacterSheetPairVerifier.folded([pair.section ?? "", pair.label, pair.value].joined(separator: "\u{1F}"))).inserted {
            pairs.append(CharacterSheetKeyCase.normalized(pair))
        }
    }

    /// The pairs of a page that is a ruled grid, or `nil`.
    static func gridPairs(of page: PDFPage, number: Int) -> [CharacterSheetPair]? {
        let words = PdfLayerReader.words(of: page).words.map {
            CharacterSheetGridReader.Word(text: $0.text, rect: $0.rect, size: $0.fontSize)
        }
        // A word processor draws the borders of its cells as thin filled bars; a sheet drawn with
        // stroked lines and boxes is a printed form and is paired by position.
        return CharacterSheetGridReader.pairs(
            of: words, shapes: CharacterSheetDrawingReader.shapes(of: page).filter { $0.kind == .fill }.map(\.rect),
            page: number, pageSize: PdfPageImage.bounds(of: page).size
        )
    }

    // MARK: - Pieces of a PDF page

    /// The boxes of all fields of a form, filled or not: the cells of its tables touch each other,
    /// the cells of two tables do not.
    static func fieldBoxes(of page: PDFPage) -> [CGRect] {
        let transform = PdfPageImage.readerTransform(of: page)
        return page.annotations.filter { $0.type == "Widget" }.map { $0.bounds.applying(transform) }
    }

    /// The filled text and choice fields of a form and the free text typed onto the page, each at
    /// the place of its box.
    static func widgetPieces(of page: PDFPage) -> [CharacterSheetPiece] {
        let transform = PdfPageImage.readerTransform(of: page)
        return page.annotations.compactMap { annotation in
            let isFreeText = annotation.type == PDFAnnotationSubtype.freeText.rawValue.dropFirst().description
            // `widgetFieldType` is only defined for widgets; read it for nothing else.
            let isFilledField = annotation.type == "Widget"
                && (annotation.widgetFieldType == .text || annotation.widgetFieldType == .choice)
            guard isFreeText || isFilledField else { return nil }
            let value = (annotation.widgetStringValue ?? annotation.contents ?? "")
                .split(whereSeparator: \.isNewline).joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { return nil }
            return CharacterSheetPiece(text: value, rect: annotation.bounds.applying(transform), role: .value)
        }
    }

    /// The text of the page as phrases. The text layer's order scatters a sheet, so its words
    /// (`PdfLayerReader`, each placed through a selection of its own) are put into rows, and a row is
    /// split where the gap between two tokens is wider than a word space (a label and its value are
    /// two pieces) or where the writing changes between bold and regular.
    ///
    /// When a page without a form has bold text next to regular text, the bold text is what was
    /// filled in (a value) and the regular text without a digit is printed (a label).
    static func textPieces(of page: PDFPage, role: CharacterSheetPiece.Role, columnEdges: [CGFloat] = [], valueBoxes: [CGRect] = [], knownLabels: Set<String> = [], pageIndex: Int = 0) -> [CharacterSheetPiece] {
        typealias Token = TextToken
        // A sheet calls only a face named bold bold (not black or heavy).
        var tokens: [Token] = PdfLayerReader.words(of: page).words.map { word in
            Token(text: word.text, rect: word.rect, isBold: word.fontName.range(of: "bold", options: .caseInsensitive) != nil, size: word.fontSize)
        }
        tokens = proseTokens(of: tokens, pageHeight: PdfPageImage.bounds(of: page).height)
        tokens = mergingNumbers(of: tokens, inBoxes: valueBoxes)
        let boldCount = tokens.filter(\.isBold).count
        let separatesBold = role == .text && boldCount >= minimumBoldTokens && boldCount < tokens.count

        var rows: [[Token]] = []
        for token in tokens.sorted(by: { $0.rect.midY > $1.rect.midY }) {
            if let row = rows.last, let first = row.first, abs(first.rect.midY - token.rect.midY) < max(first.rect.height, token.rect.height) * 0.5 {
                rows[rows.count - 1].append(token)
            } else {
                rows.append([token])
            }
        }

        var pieces: [CharacterSheetPiece] = []
        for row in rows {
            var phrase: [String] = []
            var box = CGRect.null
            var previous: Token?
            func finish(asLabel: Bool = false) {
                defer {
                    phrase = []
                    box = .null
                }
                guard !phrase.isEmpty else { return }
                let text = phrase.joined(separator: " ")
                var pieceRole = asLabel ? .label : role
                if !asLabel, separatesBold, let previous {
                    if previous.isBold {
                        pieceRole = .value
                    } else if !text.contains(where: \.isNumber) {
                        pieceRole = .label
                    } else if !text.contains(where: \.isLetter) {
                        // A number in regular type next to filled-in bold text is printed (a
                        // tracker's scale, a modifier): not a value.
                        return
                    }
                }
                if pieceRole == .text, CharacterSheetPrintedPhrases.contains(text, at: box, pageIndex: pageIndex) || knownLabels.contains(CharacterSheetPairVerifier.folded(CharacterSheetPairVerifier.trimmedLabel(text))) { pieceRole = .label }
                pieces.append(CharacterSheetPiece(text: text, rect: box, role: pieceRole))
            }
            for token in row.sorted(by: { $0.rect.minX < $1.rect.minX }) {
                if let previous {
                    let isFarApart = token.rect.minX - previous.rect.maxX > max(previous.rect.height, token.rect.height) * 0.8
                    let crossesColumn = token.text.contains { $0.isLetter || $0.isNumber } && columnEdges.contains { $0 > previous.rect.maxX && $0 < token.rect.minX }
                    if isFarApart || crossesColumn || (separatesBold && token.isBold != previous.isBold) { finish() }
                }
                phrase.append(token.text)
                box = box.union(token.rect)
                previous = token
                // A word with a colon ends its label.
                if role == .text, token.text.hasSuffix(":") { finish(asLabel: true) }
            }
            finish()
        }
        return pieces
    }

    /// The numbers of a value box (the value, its half and its fifth, set in a box split into
    /// three) are one token: the value first, then the others from top to bottom.
    private static func mergingNumbers(of tokens: [TextToken], inBoxes boxes: [CGRect]) -> [TextToken] {
        guard !boxes.isEmpty else { return tokens }
        var result = tokens
        for box in boxes {
            let region = box.insetBy(dx: -1.5, dy: -1.5)
            // The text layer joins two numbers set above each other (`70` and `14`) into one word.
            for index in result.indices.reversed() {
                let token = result[index]
                guard token.isBold, token.text.count == 4, token.text.allSatisfy(\.isNumber),
                      region.contains(CGPoint(x: token.rect.midX, y: token.rect.midY)) else { continue }
                let half = token.rect.width / 2
                let left = TextToken(text: String(token.text.prefix(2)), rect: CGRect(x: token.rect.minX, y: token.rect.minY, width: half, height: token.rect.height), isBold: token.isBold, size: token.size)
                let right = TextToken(text: String(token.text.suffix(2)), rect: CGRect(x: token.rect.minX + half, y: token.rect.minY, width: half, height: token.rect.height), isBold: token.isBold, size: token.size)
                result.replaceSubrange(index...index, with: [left, right])
            }
            let inside = result.indices.filter { index in
                let token = result[index]
                return token.isBold && region.contains(CGPoint(x: token.rect.midX, y: token.rect.midY)) && token.text.count <= 4 && token.text.allSatisfy(\.isNumber)
            }
            guard inside.count >= 2 else { continue }
            let members = inside.map { result[$0] }
            let first = members.min { $0.rect.minX < $1.rect.minX }
            let others = members.filter { $0.rect != first?.rect }.sorted { $0.rect.midY > $1.rect.midY }
            guard let first else { continue }
            let merged = TextToken(
                text: ([first] + others).map(\.text).joined(separator: " "),
                rect: members.reduce(CGRect.null) { $0.union($1.rect) },
                isBold: members.contains { $0.isBold },
                size: members.map(\.size).max() ?? 0
            )
            for index in inside.reversed() { result.remove(at: index) }
            result.append(merged)
        }
        return result
    }

    struct TextToken {
        let text: String
        let rect: CGRect
        let isBold: Bool
        let size: CGFloat
    }

    /// A page of running text (a background story) keeps the words set in its text size, the bold
    /// ones and the page's heading. Anything else is the form's printed text under the page's
    /// white panel, which the text layer still has.
    static let minimumProseTokens = 150
    static let proseShare = 0.6

    private static func proseTokens(of tokens: [TextToken], pageHeight: CGFloat) -> [TextToken] {
        guard tokens.count >= minimumProseTokens else { return tokens }
        var counts: [Int: Int] = [:]
        for token in tokens { counts[Int((token.size * 10).rounded()), default: 0] += 1 }
        guard let dominant = counts.max(by: { $0.value < $1.value }), Double(dominant.value) / Double(tokens.count) >= proseShare else { return tokens }
        let size = CGFloat(dominant.key) / 10
        let body = tokens.filter { abs($0.size - size) < 0.05 }
        // Anything else stays when it is a heading (much larger than the text, or at the top of the
        // page), unless it lies over the text.
        return tokens.filter { token in
            if abs(token.size - size) < 0.05 { return true }
            guard (token.isBold && token.size >= size * 1.5) || (token.rect.minY > pageHeight * 0.9 && token.size > size + 3) else { return false }
            let area = token.rect.width * token.rect.height
            return !body.contains { other in
                let overlap = other.rect.intersection(token.rect)
                return !overlap.isNull && overlap.width * overlap.height > area * 0.2
            }
        }
    }

    /// At least this many bold words make bold a sign of filled-in text.
    static let minimumBoldTokens = 3

    // MARK: - Pieces of a picture

    // The page picture and the text recognition are general PDF code: `PdfPageImage` and `PdfTextRecognizer`.

    /// The long side of the page a photo of a sheet stands for, in points: an A4 page.
    static let pictureLongSide: CGFloat = 842

    /// What Vision read, as pieces on a page of `pageSize` points. Vision places a line between 0 and 1, and the distances
    /// of the pairing are written in points: in 0...1 one of them spans the whole page.
    static func pieces(
        of lines: [PdfRecognizedLine], pageSize: CGSize, knownLabels: Set<String> = [], pageIndex: Int = 0
    ) -> [CharacterSheetPiece] {
        lines.map { line in
            let rect = line.rect.applying(CGAffineTransform(scaleX: pageSize.width, y: pageSize.height))
            // Printed on the sheet, as for the words of a text layer: a label, whatever Vision read around it.
            let isPrinted = CharacterSheetPrintedPhrases.contains(line.text, at: rect, pageIndex: pageIndex)
                || knownLabels.contains(CharacterSheetPairVerifier.folded(CharacterSheetPairVerifier.trimmedLabel(line.text)))
            return CharacterSheetPiece(text: line.text, rect: rect, role: isPrinted ? .label : .text)
        }
    }

    /// The page a picture of `pixelSize` stands for: its shape, with the long side of `pictureLongSide`.
    static func pageSize(ofPicture pixelSize: CGSize) -> CGSize {
        let longSide = max(pixelSize.width, pixelSize.height)
        guard longSide > 0 else { return CGSize(width: 595, height: pictureLongSide) }
        let scale = pictureLongSide / longSide
        return CGSize(width: pixelSize.width * scale, height: pixelSize.height * scale)
    }

    /// The same for the picture at `url`, upright as Vision reads it.
    private static func pageSize(ofImageAt url: URL) -> CGSize {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Double,
              let height = properties[kCGImagePropertyPixelHeight] as? Double else { return pageSize(ofPicture: .zero) }
        // The orientations from 5 on turn the picture by a quarter.
        let isSideways = (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return pageSize(ofPicture: CGSize(width: isSideways ? height : width, height: isSideways ? width : height))
    }
}

#endif

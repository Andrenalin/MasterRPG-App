// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import PDFKit
import Vision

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
    /// Pages with fewer characters on average than this are pictures.
    static let minimumCharactersPerPage = 40

    /// The pairs of the first `pageLimit` pages. Runs on the caller's actor (PDFKit objects are not
    /// `Sendable`).
    /// - Parameter knownLabels: names a reference Character has (its entries): printed text with such a
    ///   name is a label, whatever its type. They add to what the reader knows, nothing depends on them.
    public static func pairs(of document: PDFDocument, pageLimit: Int = 8, knownLabels: [String] = []) async throws -> CharacterSheetGeometry {
        let known = Set(knownLabels.map { CharacterSheetPairVerifier.folded($0) }.filter { !$0.isEmpty })
        let count = min(max(pageLimit, 0), document.pageCount)
        var pairs: [CharacterSheetPair] = []
        var seenLabels: Set<String> = []
        var pieceCount = 0
        var characters = 0
        var pagePieces: [(number: Int, size: CGSize, pieces: [CharacterSheetPiece], fields: [CGRect], isForm: Bool)] = []

        for index in 0..<count {
            guard let page = document.page(at: index) else { continue }
            let widgets = widgetPieces(of: page)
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
            characters += text.reduce(0) { $0 + $1.text.count }
            pieceCount += widgets.count + text.count
            pagePieces.append((index + 1, page.bounds(for: .mediaBox).size, text + widgets, fields, widgets.count >= minimumFormFields))
        }
        if characters >= minimumCharactersPerPage * max(count, 1)
            || pagePieces.contains(where: { $0.pieces.contains { $0.role == .value } }) {
            for page in pagePieces {
                append(CharacterSheetPairing.pairs(of: page.pieces, page: page.number, pageSize: page.size, fields: page.fields, isForm: page.isForm), to: &pairs, seen: &seenLabels)
            }
            return CharacterSheetGeometry(pairs: pairs, source: .textLayer, pieceCount: pieceCount)
        }

        // No text layer: the pages are pictures.
        pieceCount = 0
        for index in 0..<count {
            try Task.checkCancellation()
            guard let page = document.page(at: index), let image = renderedImage(of: page) else { continue }
            let pieces = try await recognizedPieces(image: image)
            pieceCount += pieces.count
            append(CharacterSheetPairing.pairs(of: pieces, page: index + 1, pageSize: CGSize(width: 1, height: 1)), to: &pairs, seen: &seenLabels)
        }
        return CharacterSheetGeometry(pairs: pairs, source: .ocr, pieceCount: pieceCount)
    }

    /// The pairs of a photo or scan of a sheet.
    public static func pairs(ofImageAt url: URL) async throws -> CharacterSheetGeometry {
        let pieces = try await recognizedPieces(url: url)
        var pairs: [CharacterSheetPair] = []
        var seen: Set<String> = []
        append(CharacterSheetPairing.pairs(of: pieces, page: 1, pageSize: CGSize(width: 1, height: 1)), to: &pairs, seen: &seen)
        return CharacterSheetGeometry(pairs: pairs, source: .ocr, pieceCount: pieces.count)
    }


    /// A label with the same value is kept once per sheet (a page that repeats it), the first in
    /// reading order. Labels are written `Volk`, not `VOLK` (`CharacterSheetKeyCase`).
    private static func append(_ new: [CharacterSheetPair], to pairs: inout [CharacterSheetPair], seen: inout Set<String>) {
        for pair in new where !pair.table.isEmpty || seen.insert(CharacterSheetPairVerifier.folded(pair.label + "\u{1F}" + pair.value)).inserted {
            pairs.append(CharacterSheetKeyCase.normalized(pair))
        }
    }

    // MARK: - Pieces of a PDF page

    /// The boxes of all fields of a form, filled or not: the cells of its tables touch each other,
    /// the cells of two tables do not.
    static func fieldBoxes(of page: PDFPage) -> [CGRect] {
        page.annotations.filter { $0.widgetFieldType != nil || $0.type == "Widget" }.map(\.bounds)
    }

    /// The filled text and choice fields of a form and the free text typed onto the page, each at
    /// the place of its box.
    static func widgetPieces(of page: PDFPage) -> [CharacterSheetPiece] {
        page.annotations.compactMap { annotation in
            let isFreeText = annotation.type == PDFAnnotationSubtype.freeText.rawValue.dropFirst().description
            guard isFreeText || annotation.widgetFieldType == .text || annotation.widgetFieldType == .choice else { return nil }
            let value = (annotation.widgetStringValue ?? annotation.contents ?? "")
                .split(whereSeparator: \.isNewline).joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { return nil }
            return CharacterSheetPiece(text: value, rect: annotation.bounds, role: .value)
        }
    }

    /// The text of the page as phrases. The text layer's order scatters a sheet and its character
    /// boxes drift out of step with the string, so every whitespace-separated token is placed
    /// through a selection of its own range, put into rows, and a row is split where the gap
    /// between two tokens is wider than a word space (a label and its value are two pieces) or
    /// where the writing changes between bold and regular.
    ///
    /// When a page without a form has bold text next to regular text, the bold text is what was
    /// filled in (a value) and the regular text without a digit is printed (a label).
    static func textPieces(of page: PDFPage, role: CharacterSheetPiece.Role, columnEdges: [CGFloat] = [], valueBoxes: [CGRect] = [], knownLabels: Set<String> = [], pageIndex: Int = 0) -> [CharacterSheetPiece] {
        guard let string = page.string else { return [] }
        typealias Token = TextToken
        var tokens: [Token] = []
        for match in string.matches(of: #/\S+/#) {
            let text = String(match.output).replacingOccurrences(of: "\u{FFFC}", with: "")
            guard !text.isEmpty, let selection = page.selection(for: NSRange(match.range, in: string)) else { continue }
            let rect = selection.bounds(for: page)
            guard rect.width > 0, rect.height > 0, !rect.isInfinite, !rect.isNull else { continue }
            let font = fontInfo(selection)
            tokens.append(Token(text: text, rect: rect, isBold: font.isBold, size: font.size))
        }
        tokens = proseTokens(of: tokens, pageHeight: page.bounds(for: .mediaBox).height)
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

    private static func fontInfo(_ selection: PDFSelection) -> (isBold: Bool, size: CGFloat) {
        guard let attributed = selection.attributedString, attributed.length > 0,
              let font = attributed.attributes(at: 0, effectiveRange: nil)[.font] as? NSObject,
              let name = font.value(forKey: "fontName") as? String
        else { return (false, 0) }
        return (name.localizedStandardContains("bold"), CGFloat((font.value(forKey: "pointSize") as? Double) ?? 0))
    }

    // MARK: - Pieces of a picture

    /// A page as a picture, long side `longSide` pixels, white background.
    static func renderedImage(of page: PDFPage, longSide: CGFloat = 2600) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let scale = longSide / max(bounds.width, bounds.height)
        let width = Int((bounds.width * scale).rounded())
        let height = Int((bounds.height * scale).rounded())
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -bounds.minX, y: -bounds.minY)
        page.draw(with: .mediaBox, to: context)
        return context.makeImage()
    }

    private static func recognizedPieces(image: CGImage) async throws -> [CharacterSheetPiece] {
        pieces(of: try await recognitionRequest().perform(on: image, orientation: nil))
    }

    private static func recognizedPieces(url: URL) async throws -> [CharacterSheetPiece] {
        pieces(of: try await recognitionRequest().perform(on: url, orientation: nil))
    }

    private static func recognitionRequest() -> RecognizeTextRequest {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true
        return request
    }

    private static func pieces(of observations: [RecognizedTextObservation]) -> [CharacterSheetPiece] {
        observations.compactMap { observation in
            guard let text = observation.topCandidates(1).first?.string, !text.isEmpty else { return nil }
            return CharacterSheetPiece(text: text, rect: observation.boundingBox.cgRect, role: .text)
        }
    }
}

#endif

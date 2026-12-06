// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import PDFKit
import Vision

/// The text of a character sheet in rows, and where it came from.
public struct CharacterSheetPages: Sendable, Equatable {
    public enum Source: String, Sendable, Equatable {
        /// The PDF's own text and the values of its form fields.
        case textLayer
        /// Vision read the pictures of the pages: a scan or a photo.
        case ocr
    }

    public let pages: [CharacterPdfPage]
    public let source: Source
    /// How many filled form fields the PDF has.
    public let formFieldCount: Int

    public init(pages: [CharacterPdfPage], source: Source, formFieldCount: Int = 0) {
        self.pages = pages
        self.source = source
        self.formFieldCount = formFieldCount
    }
}

/// Reads a character sheet into rows of text that keep what stands next to what. A sheet is a
/// layout, not prose: the PDF's text order scatters labels and values (and a form keeps the values
/// in fields, not in the text), so every piece of text, every filled form field and every
/// recognized word is placed by its position on the page, then ordered into rows from top to
/// bottom and left to right inside a row.
///
/// A PDF without a text layer, and a photo, are read with Vision.
public enum CharacterSheetTextReader {
    /// The characters of one page that are kept; a sheet page has far fewer.
    static let maximumCharactersPerPage = 6_000
    /// Pages with fewer characters on average than this are pictures.
    static let minimumCharactersPerPage = 40
    /// A form with this many filled fields has its values.
    static let minimumFormFields = 3
    static let separator = "   "
    static let pageLimit = 8

    /// The first `pageLimit` pages of `document`. Runs on the caller's actor (PDFKit objects are
    /// not `Sendable`).
    public static func pages(of document: PDFDocument, pageLimit: Int = 8) async throws -> CharacterSheetPages {
        let count = min(max(pageLimit, 0), document.pageCount)
        var pages: [CharacterPdfPage] = []
        var fieldCount = 0
        for index in 0..<count {
            guard let page = document.page(at: index) else { continue }
            let widgets = widgetPieces(of: page)
            fieldCount += widgets.count
            let text = rows(from: textPieces(of: page) + widgets)
            if !text.isEmpty {
                pages.append(CharacterPdfPage(number: index + 1, text: String(text.prefix(maximumCharactersPerPage))))
            }
        }
        let characters = pages.reduce(0) { $0 + $1.text.count }
        if fieldCount >= minimumFormFields || characters >= minimumCharactersPerPage * max(count, 1) {
            return CharacterSheetPages(pages: pages, source: .textLayer, formFieldCount: fieldCount)
        }

        var recognized: [CharacterPdfPage] = []
        for index in 0..<count {
            try Task.checkCancellation()
            guard let page = document.page(at: index), let image = renderedImage(of: page) else { continue }
            let text = try await recognizedText(image: image)
            if !text.isEmpty {
                recognized.append(CharacterPdfPage(number: index + 1, text: String(text.prefix(maximumCharactersPerPage))))
            }
        }
        return CharacterSheetPages(pages: recognized, source: .ocr, formFieldCount: fieldCount)
    }

    /// A photo or scan of a sheet: one page.
    public static func pages(ofImageAt url: URL) async throws -> CharacterSheetPages {
        let text = try await recognizedText(url: url)
        let pages = text.isEmpty ? [] : [CharacterPdfPage(number: 1, text: String(text.prefix(maximumCharactersPerPage)))]
        return CharacterSheetPages(pages: pages, source: .ocr)
    }

    // MARK: - Pieces and rows

    /// A piece of text with its place on the page.
    struct Piece: Equatable {
        let text: String
        let minX: Double
        let midY: Double
        let height: Double
    }

    /// The lines of the text layer, each at its own position.
    static func textPieces(of page: PDFPage) -> [Piece] {
        let bounds = page.bounds(for: .mediaBox)
        guard let selection = page.selection(for: bounds) else { return [] }
        return selection.selectionsByLine().compactMap { line in
            guard let text = line.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            let box = line.bounds(for: page)
            return Piece(text: text, minX: box.minX, midY: box.midY, height: box.height)
        }
    }

    /// The filled text and choice fields of a form, each at the place of its box.
    static func widgetPieces(of page: PDFPage) -> [Piece] {
        page.annotations.compactMap { annotation in
            guard annotation.widgetFieldType == .text || annotation.widgetFieldType == .choice else { return nil }
            let value = (annotation.widgetStringValue ?? annotation.contents ?? "")
                .split(whereSeparator: \.isNewline).joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { return nil }
            return Piece(text: value, minX: annotation.bounds.minX, midY: annotation.bounds.midY, height: annotation.bounds.height)
        }
    }

    /// `pieces` as rows of text: top to bottom (`midY` grows upwards), left to right in a row. A
    /// piece belongs to a row when its middle is within half a line height of the row's first.
    static func rows(from pieces: [Piece]) -> String {
        var rows: [[Piece]] = []
        for piece in pieces.sorted(by: { $0.midY > $1.midY }) {
            if let row = rows.last, let first = row.first, abs(first.midY - piece.midY) < max(first.height, piece.height) * 0.5 {
                rows[rows.count - 1].append(piece)
            } else {
                rows.append([piece])
            }
        }
        return rows
            .map { $0.sorted { $0.minX < $1.minX }.map(\.text).joined(separator: separator) }
            .joined(separator: "\n")
    }

    // MARK: - OCR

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

    static func recognizedText(image: CGImage) async throws -> String {
        rows(from: pieces(of: try await recognitionRequest().perform(on: image, orientation: nil)))
    }

    static func recognizedText(url: URL) async throws -> String {
        rows(from: pieces(of: try await recognitionRequest().perform(on: url, orientation: nil)))
    }

    private static func recognitionRequest() -> RecognizeTextRequest {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true
        return request
    }

    private static func pieces(of observations: [RecognizedTextObservation]) -> [Piece] {
        observations.compactMap { observation in
            guard let text = observation.topCandidates(1).first?.string, !text.isEmpty else { return nil }
            let box = observation.boundingBox.cgRect
            return Piece(text: text, minX: box.minX, midY: box.midY, height: box.height)
        }
    }
}

#endif

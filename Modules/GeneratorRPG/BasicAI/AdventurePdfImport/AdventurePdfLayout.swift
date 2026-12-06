// @copyright André Trettin

import CoreGraphics
import Foundation

/// One line of text of a PDF page with its place and type. PDF coordinates: the origin is at the
/// bottom left, `maxY` is the top of the line.
struct AdventureLayoutLine: Sendable, Equatable {
    var text: String
    var bounds: CGRect
    var fontSize: CGFloat
    /// Most of the line is set in a bold face.
    var isBold: Bool
    var isItalic: Bool
}

/// What PDFKit knows about one page: its lines, its pictures, and the text as the PDF itself
/// orders it (to check the result against).
struct AdventurePageLayout: Sendable, Equatable {
    var number: Int
    var size: CGSize
    var lines: [AdventureLayoutLine]
    /// Places where the page shows a picture or a character that is no text (PDFKit writes an
    /// object replacement character). Titles drawn as pictures are among them.
    var pictures: [CGRect]
    /// `PDFPage.string`.
    var rawText: String
}

#if !os(tvOS)

import PDFKit

/// Reads the lines of a PDF page with their places and fonts.
enum AdventurePdfPageReader {
    /// The layout of `page`. `PDFPage` is not `Sendable`: call it where the document lives.
    static func layout(of page: PDFPage, number: Int) -> AdventurePageLayout {
        let bounds = page.bounds(for: .mediaBox)
        var lines: [AdventureLayoutLine] = []
        var pictures: [CGRect] = []
        if let selection = page.selection(for: bounds) {
            for line in selection.selectionsByLine() {
                let text = line.string ?? ""
                let rect = line.bounds(for: page)
                guard rect.width > 0, rect.height > 0 else { continue }
                if text.unicodeScalars.allSatisfy({ $0 == "\u{FFFC}" || $0.properties.isWhitespace }) {
                    pictures.append(rect)
                    continue
                }
                let style = fontStyle(of: line)
                let segments = rect.width > bounds.width * Self.wideLineShare ? splitAtGutters(line, on: page, style: style) : nil
                for segment in segments ?? [(text, rect)] {
                    if segments == nil, let heading = runInHeading(of: line, text: segment.text) {
                        // "EINLEITUNG Findet ein Akolyth…": the title and the first line of its text.
                        let share = CGFloat(heading.length) / CGFloat(max(segment.text.count, 1))
                        let split = segment.bounds.minX + segment.bounds.width * share
                        let head = CGRect(x: segment.bounds.minX, y: segment.bounds.minY, width: split - segment.bounds.minX, height: segment.bounds.height)
                        let rest = CGRect(x: split, y: segment.bounds.minY, width: segment.bounds.maxX - split, height: segment.bounds.height)
                        lines.append(AdventureLayoutLine(text: String(segment.text.prefix(heading.length)), bounds: head, fontSize: heading.size, isBold: false, isItalic: false))
                        lines.append(AdventureLayoutLine(text: String(segment.text.dropFirst(heading.length)), bounds: rest, fontSize: heading.restSize, isBold: false, isItalic: false))
                        continue
                    }
                    lines.append(AdventureLayoutLine(text: segment.text, bounds: segment.bounds, fontSize: style.size, isBold: style.isBold, isItalic: style.isItalic))
                }
            }
        }
        return AdventurePageLayout(number: number, size: bounds.size, lines: lines, pictures: mergedPictures(pictures), rawText: page.string ?? "")
    }

    /// PDFKit joins text of neighbouring columns into one line when their baselines are the same.
    /// Only lines wider than this share of the page can hold more than one column.
    static let wideLineShare: CGFloat = 0.35

    /// The line cut at every gap that is too wide for a space between words: the gutter between
    /// two columns. Nil when there is no such gap or the character boxes do not fit the text (they
    /// can drift out of step with the page string), so the line stays whole.
    private static func splitAtGutters(_ line: PDFSelection, on page: PDFPage, style: (size: CGFloat, isBold: Bool, isItalic: Bool)) -> [(text: String, bounds: CGRect)]? {
        guard line.numberOfTextRanges(on: page) == 1, let pageText = page.string as NSString? else { return nil }
        let range = line.range(at: 0, on: page)
        guard range.length > 0, NSMaxRange(range) <= pageText.length else { return nil }
        let minimumGap = max(style.size * 1.2, 8)
        var segments: [(range: NSRange, bounds: CGRect)] = []
        var current: (range: NSRange, bounds: CGRect)?
        for index in range.location..<NSMaxRange(range) {
            let character = pageText.substring(with: NSRange(location: index, length: 1))
            if character.allSatisfy(\.isWhitespace) || character == "\u{FFFC}" {
                if var open = current { open.range.length += 1; current = open }
                continue
            }
            let box = page.characterBounds(at: index)
            guard box.width > 0, box.height > 0 else { return nil }
            if var open = current {
                if box.minX - open.bounds.maxX > minimumGap {
                    segments.append(open)
                    current = (NSRange(location: index, length: 1), box)
                } else {
                    open.range.length = index + 1 - open.range.location
                    open.bounds = open.bounds.union(box)
                    current = open
                }
            } else {
                current = (NSRange(location: index, length: 1), box)
            }
        }
        if let current { segments.append(current) }
        guard segments.count > 1 else { return nil }
        return segments.map { (pageText.substring(with: $0.range), $0.bounds) }
    }

    /// A title run into the text: the line starts in a font much larger than the rest of it. The
    /// number of characters of the title and its size, or nil.
    private static func runInHeading(of selection: PDFSelection, text: String) -> (length: Int, size: CGFloat, restSize: CGFloat)? {
        guard let attributed = selection.attributedString, attributed.length == text.utf16.count, attributed.length > 8 else { return nil }
        var first = NSRange(location: 0, length: 0)
        var last = NSRange(location: 0, length: 0)
        guard let firstFont = attributed.attribute(.font, at: 0, effectiveRange: &first) as? NSObject,
              let lastFont = attributed.attribute(.font, at: attributed.length - 1, effectiveRange: &last) as? NSObject,
              let size = firstFont.value(forKey: "pointSize") as? Double,
              let restSize = lastFont.value(forKey: "pointSize") as? Double,
              first.length >= 3, last.length >= 3, first.location != last.location,
              size >= restSize * 1.25 else {
            return nil
        }
        let characters = (text as NSString).substring(to: first.length).trimmingCharacters(in: .whitespaces).count
        return characters >= 3 ? (first.length, CGFloat(size), CGFloat(restSize)) : nil
    }

    /// The size and weight of a line: the face that sets most of its characters. Read through key
    /// value coding so no UIKit or AppKit type is needed.
    private static func fontStyle(of selection: PDFSelection) -> (size: CGFloat, isBold: Bool, isItalic: Bool) {
        guard let attributed = selection.attributedString, attributed.length > 0 else { return (0, false, false) }
        var characters: [String: Int] = [:]
        var sizes: [CGFloat: Int] = [:]
        attributed.enumerateAttribute(.font, in: NSRange(location: 0, length: attributed.length)) { value, range, _ in
            guard let font = value as? NSObject, let name = font.value(forKey: "fontName") as? String else { return }
            characters[name, default: 0] += range.length
            let size = CGFloat((font.value(forKey: "pointSize") as? Double) ?? 0)
            sizes[size, default: 0] += range.length
        }
        let total = max(characters.values.reduce(0, +), 1)
        let bold = characters.filter { $0.key.localizedStandardContains("bold") || $0.key.localizedStandardContains("black") || $0.key.localizedStandardContains("heavy") }
            .values.reduce(0, +)
        let italic = characters.filter { $0.key.localizedStandardContains("italic") || $0.key.localizedStandardContains("oblique") }
            .values.reduce(0, +)
        let size = sizes.max { $0.value < $1.value }?.key ?? 0
        return (size, Double(bold) / Double(total) >= 0.8, Double(italic) / Double(total) >= 0.8)
    }

    /// Pieces of one picture that PDFKit reports one by one (a title drawn as four pieces, a
    /// picture in two rows) become one rectangle: pieces on the same row that touch or overlap.
    static func mergedPictures(_ pieces: [CGRect]) -> [CGRect] {
        var merged: [CGRect] = []
        for piece in pieces.sorted(by: { $0.minX < $1.minX }) {
            if let index = merged.firstIndex(where: { isSameRow($0, piece) && piece.minX - $0.maxX <= 6 }) {
                merged[index] = merged[index].union(piece)
            } else {
                merged.append(piece)
            }
        }
        return merged
    }

    private static func isSameRow(_ first: CGRect, _ second: CGRect) -> Bool {
        let overlap = min(first.maxY, second.maxY) - max(first.minY, second.minY)
        return overlap >= 0.6 * min(first.height, second.height)
    }
}

#endif

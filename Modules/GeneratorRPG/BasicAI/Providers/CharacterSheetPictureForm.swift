// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import PDFKit

/// A form whose printed side is a picture: the blank sheet as one image, with the values typed over it. The text layer
/// holds the values only, so the labels are read from the picture with Vision and the borders of its boxes are traced,
/// and the page is paired like a form with fields.
enum CharacterSheetPictureForm {
    /// A picture that covers this share of the page can be a printed form.
    static let minimumPictureShare: CGFloat = 0.6
    /// A form prints many labels: at least this many names every sheet knows.
    static let minimumPictureLabels = 8
    /// Type below this share of the typed numbers' size is a remark beside a value ("Zäh +1"), not the value.
    static let remarkSize: CGFloat = 0.65
    /// A piece between two lines no further than this from it stands in a cell.
    static let cellReach: CGFloat = 20
    static let renderLongSide: CGFloat = 3000

    /// The pairs of `page`, or `nil` when it is no picture form.
    static func pairs(of page: PDFPage, number: Int, knownLabels: Set<String>) async throws -> [CharacterSheetPair]? {
        let bounds = PdfPageImage.bounds(of: page)
        let area = bounds.width * bounds.height
        guard area > 0, !PdfScannedPage.isScanned(page),
              PdfPageImageFinder.images(on: page, number: number).contains(where: { $0.rect.width * $0.rect.height >= area * minimumPictureShare })
        else { return nil }
        let words = withoutDoubles(PdfLayerReader.words(of: page).words)
        guard !words.isEmpty, let image = PdfPageImage.render(page, longSide: renderLongSide) else { return nil }
        let rules = PdfScannedRules.lines(of: page)
        let typed = words.map(\.rect)
        let language = Locale.Language(identifier: "de")
        var labels = labelPieces(
            of: try await PdfTextRecognizer.wordLines(in: image, language: language), in: bounds, typed: typed, rules: rules
        )
        // The picture is the form only when it prints more labels than the text does; else it is a background.
        let printed = labels.count { isKnown($0.text, knownLabels) }
        guard printed >= minimumPictureLabels, printed > words.count(where: { isKnown($0.text, knownLabels) }) else { return nil }

        let typedSize = numberSize(of: words)
        let remarks = words.filter { $0.fontSize < typedSize * remarkSize && !isInCell($0.rect, rules: rules) }
        let values = phrases(of: words.filter { word in !remarks.contains(word) }, rules: rules)

        // Small print under a number (a coin's name) is read from a close look only.
        labels = withoutArtwork(labels)
        for value in values where value.text.count <= 4 && value.text.contains(where: \.isNumber) {
            try Task.checkCancellation()
            let below = CGRect(x: value.rect.midX - 28, y: value.rect.minY - 26, width: 56, height: value.rect.height + 30).intersection(bounds)
            guard !below.isNull, !labels.contains(where: { $0.rect.intersects(below.insetBy(dx: 6, dy: 4)) }),
                  let part = image.cropping(to: pixels(of: below, on: bounds, width: CGFloat(image.width))) else { continue }
            let found = labelPieces(of: try await PdfTextRecognizer.wordLines(in: part, language: language), in: below, typed: typed, rules: rules)
            labels += found.filter { $0.text.contains(where: \.isLetter) }
        }
        // A head of two letters ("WB") is skipped by the reading of the whole page: the empty cells after a head are read alone.
        var heads = labels.compactMap { cell(around: $0.rect, rules: rules) }
        var headsRead = 0
        while headsRead < min(heads.count, maximumHeadReads) {
            let head = heads[headsRead]
            headsRead += 1
            try Task.checkCancellation()
            let beside = CGRect(x: head.maxX + 6, y: head.midY - 1, width: 2, height: 2)
            guard let next = cell(around: beside, rules: rules), !heads.contains(next),
                  !(labels.map(\.rect) + typed).contains(where: { isTaken(next, by: $0) }),
                  // With the head beside it: two letters alone are too little for Vision.
                  case let area = head.union(next).insetBy(dx: -headMargin, dy: 0),
                  let part = PdfPageImage.render(page, longSide: max(area.width, area.height) * headPixelsPerPoint, region: area) else { continue }
            let found = labelPieces(of: try await PdfTextRecognizer.wordLines(in: part, language: language), in: area, typed: typed, rules: rules)
                .filter { $0.text.contains(where: \.isLetter) && next.contains(CGPoint(x: $0.rect.midX, y: $0.rect.midY)) }
            labels += found
            if !found.isEmpty { heads.append(next) }
        }
        labels = withoutArtwork(labels).map { CharacterSheetPiece(text: mended($0.text), rect: $0.rect, role: .label) }

        // What is typed above the form is a remark about the Character, not the value of a field.
        let top = labels.map(\.rect.maxY).max() ?? bounds.maxY
        let heading = values.filter { $0.rect.minY > top }
        let form = asFields(values.filter { $0.rect.minY <= top }, rules: rules, labels: labels.map(\.rect))
        var pairs = CharacterSheetPairing.pairs(
            of: labels + form.values, page: number, pageSize: bounds.size, fields: rules + form.boxes, isForm: true
        )
        // A remark beside a field belongs to it; the others are one note with what is typed above the form.
        var notes = heading
        for remark in phrases(of: remarks, rules: rules) + form.remarks {
            guard let label = labels.min(by: { gap($0.rect, remark.rect) < gap($1.rect, remark.rect) }),
                  gap(label.rect, remark.rect) <= remarkReach else {
                notes.append(remark)
                continue
            }
            pairs.append(CharacterSheetPair(label: CharacterSheetPairVerifier.trimmedLabel(label.text), value: remark.text, page: number))
        }
        if !notes.isEmpty {
            let text = notes.sorted { ($0.rect.maxY, $1.rect.minX) > ($1.rect.maxY, $0.rect.minX) }.map(\.text).joined(separator: "\n")
            pairs.append(CharacterSheetPair(label: "Text", value: text, page: number))
        }
        return pairs
    }

    /// How far a remark may stand from the label it is about.
    static let remarkReach: CGFloat = 30

    private static func isKnown(_ text: String, _ knownLabels: Set<String>) -> Bool {
        let label = CharacterSheetPairVerifier.folded(CharacterSheetPairVerifier.trimmedLabel(mended(text)))
        return CharacterSheetPrintedPhrases.phrases.contains(label) || knownLabels.contains(label)
    }

    /// The middle size of the typed numbers, or of all words without one.
    private static func numberSize(of words: [PdfLayerWord]) -> CGFloat {
        let numbers = words.filter { $0.text.allSatisfy { $0.isNumber || $0 == "+" || $0 == "." || $0 == "," } }
        let sizes = (numbers.isEmpty ? words : numbers).map(\.fontSize).sorted()
        return sizes.isEmpty ? 0 : sizes[sizes.count / 2]
    }

    /// Whether a line runs above and below `rect`, close to it: a cell of a table, where small type is the value.
    static func isInCell(_ rect: CGRect, rules: [CGRect]) -> Bool {
        let rows = rules.filter { $0.height == 0 && $0.minX <= rect.midX && $0.maxX >= rect.midX }
        return rows.contains { $0.minY >= rect.midY && $0.minY - rect.midY <= cellReach }
            && rows.contains { $0.minY <= rect.midY && rect.midY - $0.minY <= cellReach }
    }

    /// `values` as the filled fields of a form, which are as large as their boxes: lines written above each other in one
    /// box are one value, and a value alone in its box takes the box's place on the page. Outside every box only a
    /// number with its label printed below (in an icon) is a field; it gets a box of its own, which keeps it out of the
    /// tables. Anything else there, and what is written beside a box's number, is a remark.
    static func asFields(
        _ values: [CharacterSheetPiece], rules: [CGRect], labels: [CGRect]
    ) -> (values: [CharacterSheetPiece], boxes: [CGRect], remarks: [CharacterSheetPiece]) {
        var inCells: [(cell: CGRect, values: [CharacterSheetPiece])] = []
        var result: [CharacterSheetPiece] = []
        var boxes: [CGRect] = []
        var loose: [CharacterSheetPiece] = []
        var remarks: [CharacterSheetPiece] = []
        for value in values.sorted(by: { $0.rect.maxY > $1.rect.maxY }) {
            guard let cell = cell(around: value.rect, rules: rules) else {
                let isNamed = !value.text.contains(where: \.isLetter) && labels.contains { label in
                    let isBelow = label.minX < value.rect.maxX && label.maxX > value.rect.minX
                        && label.maxY <= value.rect.minY + 4 && label.maxY >= value.rect.minY - 30
                    // An attribute's name stands beside its box, which is too small to be traced.
                    let isBeside = abs(label.midY - value.rect.midY) < value.rect.height
                        && label.maxX <= value.rect.minX && value.rect.minX - label.maxX <= maximumNameGap
                    return isBelow || isBeside
                }
                guard isNamed else {
                    loose.append(value)
                    continue
                }
                let box = value.rect.insetBy(dx: -6, dy: -value.rect.height * 0.5)
                result.append(CharacterSheetPiece(text: value.text, rect: box, role: .value))
                boxes.append(box)
                continue
            }
            guard let index = inCells.firstIndex(where: { $0.cell == cell }) else {
                inCells.append((cell, [value]))
                continue
            }
            let above = inCells[index].values.firstIndex { other in
                min(other.rect.maxX, value.rect.maxX) - max(other.rect.minX, value.rect.minX) > min(other.rect.width, value.rect.width) * 0.15
            }
            if let above {
                let other = inCells[index].values[above]
                inCells[index].values[above] = CharacterSheetPiece(text: other.text + " " + value.text, rect: other.rect.union(value.rect), role: .value)
            } else {
                inCells[index].values.append(value)
            }
        }
        for (cell, members) in inCells {
            let numbers = members.filter { isNumber($0.text) }
            let kept = numbers.count == 1 ? numbers : members
            remarks += members.filter { !kept.contains($0) }
            result += kept.count == 1 ? [CharacterSheetPiece(text: kept[0].text, rect: cell.insetBy(dx: 1, dy: 1), role: .value)] : kept
            boxes.append(cell)
        }
        return (result, boxes, remarks + joined(loose))
    }

    /// Typed text outside the form's boxes, put together: what stands on one line or right below ("Einbetten" and "2",
    /// "GM" and "757").
    static func joined(_ pieces: [CharacterSheetPiece]) -> [CharacterSheetPiece] {
        var result: [CharacterSheetPiece] = []
        for piece in pieces.sorted(by: { ($0.rect.maxY, $1.rect.minX) > ($1.rect.maxY, $0.rect.minX) }) {
            let height = piece.rect.height
            guard let index = result.firstIndex(where: { other in
                let isBeside = abs(other.rect.midY - piece.rect.midY) < height * 0.5
                    && piece.rect.minX >= other.rect.minX && piece.rect.minX - other.rect.maxX < height * 4
                let isBelow = min(other.rect.maxX, piece.rect.maxX) > max(other.rect.minX, piece.rect.minX)
                    && other.rect.minY - piece.rect.maxY < height * 0.4 && other.rect.minY >= piece.rect.minY
                return (isBeside && !isNumber(other.text)) || (isBelow && !other.text.contains(where: \.isNumber) && isNumber(piece.text))
            }) else {
                result.append(piece)
                continue
            }
            result[index] = CharacterSheetPiece(text: result[index].text + " " + piece.text, rect: result[index].rect.union(piece.rect), role: .value)
        }
        return result
    }

    private static func isNumber(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { $0.isNumber || $0 == "." || $0 == "," || $0 == "+" }
    }

    /// Without the second drawing of a word: some programs draw text twice to make it look bold.
    static func withoutDoubles(_ words: [PdfLayerWord]) -> [PdfLayerWord] {
        var result: [PdfLayerWord] = []
        for word in words where !result.contains(where: { other in
            other.text == word.text && abs(other.rect.midX - word.rect.midX) < other.rect.height * 0.3
                && abs(other.rect.midY - word.rect.midY) < other.rect.height * 0.5
        }) {
            result.append(word)
        }
        return result
    }

    /// The box the lines draw around `rect`, when they close one of the size of a field.
    static func cell(around rect: CGRect, rules: [CGRect]) -> CGRect? {
        let columns = rules.filter { $0.width == 0 && $0.minY <= rect.midY && $0.maxY >= rect.midY }.map(\.minX)
        let rows = rules.filter { $0.height == 0 && $0.minX <= rect.midX && $0.maxX >= rect.midX }.map(\.minY)
        guard let left = columns.filter({ $0 <= rect.midX }).max(), let right = columns.filter({ $0 > rect.midX }).min(),
              let bottom = rows.filter({ $0 <= rect.midY }).max(), let top = rows.filter({ $0 > rect.midY }).min(),
              right - left <= maximumCellSize.width, top - bottom <= maximumCellSize.height else { return nil }
        return CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
    }

    static let maximumCellSize = CGSize(width: 260, height: 70)
    static let maximumNameGap: CGFloat = 90
    /// The cells read on their own: at most this many of a page, drawn this fine.
    static let maximumHeadReads = 24
    static let headPixelsPerPoint: CGFloat = 5
    /// A head's letters reach the lines of its cell: Vision wants some room beside them.
    static let headMargin: CGFloat = 4
    static let takenShare: CGFloat = 0.3
    /// Marks Vision reads into an icon, which are no part of a label.
    static let bullets: Set<String> = ["•", "·", "●", "○", "◦", "*"]
    static let iconReadings: Set<String> = ["O", "CO", "OC", "OO"]

    /// Whether `text` fills enough of `cell` that the cell needs no reading of its own. A head that only brushes the
    /// next cell does not take it.
    static func isTaken(_ cell: CGRect, by text: CGRect) -> Bool {
        let overlap = cell.intersection(text)
        return !overlap.isNull && overlap.width > min(cell.width, text.width) * takenShare && overlap.height > min(cell.height, text.height) * takenShare
    }

    /// Whether a column line runs between `left` and `right` at the height of `right`.
    private static func isDivided(_ left: CGRect, _ right: CGRect, rules: [CGRect]) -> Bool {
        rules.contains { $0.width == 0 && $0.minX > left.maxX - 1 && $0.minX < right.minX + 1 && $0.minY < right.midY && $0.maxY > right.midY }
    }

    /// The typed words as values: the words of a line that stand together, and a value written on two lines top first.
    static func phrases(of words: [PdfLayerWord], rules: [CGRect]) -> [CharacterSheetPiece] {
        var rows: [[PdfLayerWord]] = []
        for word in words.sorted(by: { $0.rect.midY > $1.rect.midY }) {
            if let first = rows.last?.first, abs(first.rect.midY - word.rect.midY) < min(first.rect.height, word.rect.height) * 0.6 {
                rows[rows.count - 1].append(word)
            } else {
                rows.append([word])
            }
        }
        var result: [CharacterSheetPiece] = []
        for row in rows {
            var members: [PdfLayerWord] = []
            var box = CGRect.null
            func finish() {
                guard !members.isEmpty else { return }
                // Words above each other are read from the top.
                let ordered = members.sorted { a, b in
                    let overlap = min(a.rect.maxX, b.rect.maxX) - max(a.rect.minX, b.rect.minX)
                    return overlap > min(a.rect.width, b.rect.width) * 0.5 ? a.rect.maxY > b.rect.maxY : a.rect.minX < b.rect.minX
                }
                result.append(CharacterSheetPiece(text: ordered.map(\.text).joined(separator: " "), rect: box, role: .value))
                members = []
                box = .null
            }
            for word in row.sorted(by: { $0.rect.minX < $1.rect.minX }) {
                if !box.isNull, word.rect.minX - box.maxX > min(box.height, word.rect.height) * 0.8 || isDivided(box, word.rect, rules: rules) { finish() }
                members.append(word)
                box = box.union(word.rect)
            }
            finish()
        }
        return result
    }

    /// What Vision read in `area` of the page that is not typed text, as labels.
    static func labelPieces(of lines: [PdfRecognizedWordLine], in area: CGRect, typed: [CGRect], rules: [CGRect]) -> [CharacterSheetPiece] {
        func isTyped(_ rect: CGRect) -> Bool {
            typed.contains { other in
                let overlap = other.intersection(rect)
                return !overlap.isNull && overlap.width * overlap.height > 0.35 * min(other.width * other.height, rect.width * rect.height)
            }
        }
        var result: [CharacterSheetPiece] = []
        for line in lines {
            var phrase: [String] = []
            var box = CGRect.null
            func finish() {
                if !phrase.isEmpty { result.append(CharacterSheetPiece(text: phrase.joined(separator: " "), rect: box, role: .label)) }
                phrase = []
                box = .null
            }
            // The round icons beside a head are read as letters ("CO GESAMT"). They keep their place in the head, which
            // names the columns under them, but not their letters.
            let hasWord = line.words.contains { $0.text.count >= 4 }
            for word in line.words where !bullets.contains(word.text) {
                let rect = CGRect(
                    x: area.minX + word.rect.minX * area.width, y: area.minY + word.rect.minY * area.height,
                    width: word.rect.width * area.width, height: word.rect.height * area.height
                )
                if isTyped(rect) {
                    finish()
                    continue
                }
                if !box.isNull, rect.minX - box.maxX > max(box.height, rect.height) * 0.8 || isDivided(box, rect, rules: rules) { finish() }
                if hasWord && iconReadings.contains(word.text) {
                    // From its middle on: a head that touches the one before it would be joined with it.
                    box = box.union(CGRect(x: rect.midX, y: rect.minY, width: rect.width / 2, height: rect.height))
                } else {
                    phrase.append(word.text)
                    box = box.union(rect)
                }
            }
            finish()
        }
        return result
    }

    /// `labels` without what belongs to the artwork: the title in display type with what is set within it, a web address
    /// and a line that explains a formula.
    static func withoutArtwork(_ labels: [CharacterSheetPiece]) -> [CharacterSheetPiece] {
        let heights = labels.map(\.rect.height).sorted()
        let typical = heights.isEmpty ? 0 : heights[heights.count / 2]
        let banners = labels.filter { $0.rect.height > typical * 2.5 }.map { $0.rect.insetBy(dx: 0, dy: -$0.rect.height * 0.4) }
        return labels.filter { label in
            !banners.contains { $0.contains(CGPoint(x: label.rect.midX, y: label.rect.midY)) }
                && !label.text.contains("=") && !label.text.lowercased().hasPrefix("www.")
        }
    }

    /// A label Vision misread in display type ("ABWENR", "AB NENR"), set right where exactly one printed label fits: with
    /// one letter off, or two that look alike.
    static func mended(_ text: String) -> String {
        let letters = text.filter { $0 != " " }
        let folded = Array(CharacterSheetPairVerifier.folded(letters))
        guard folded.count >= 6, folded.count == letters.count, !CharacterSheetPrintedPhrases.phrases.contains(CharacterSheetPairVerifier.folded(text)) else { return text }
        var fits: [(isSpaced: Bool, changes: [(index: Int, letter: Character)])] = []
        for phrase in CharacterSheetPrintedPhrases.phrases {
            let printed = phrase.filter { $0 != " " }
            guard printed.count == folded.count else { continue }
            let differences = zip(folded, printed).enumerated().filter { $0.element.0 != $0.element.1 }
            let isAlike = differences.allSatisfy { lookalikes.contains(String([$0.element.0, $0.element.1].sorted())) }
            if differences.count == 1 || (differences.count == 2 && isAlike), differences.allSatisfy(\.element.1.isLetter) {
                fits.append((phrase.contains(" "), differences.map { ($0.offset, $0.element.1) }))
            }
        }
        guard fits.count == 1, let fit = fits.first else { return text }
        var result = Array(letters)
        let isCapitals = !text.contains(where: \.isLowercase)
        for change in fit.changes {
            result[change.index] = isCapitals ? Character(change.letter.uppercased()) : change.letter
        }
        // A label of several words keeps its spaces; a space Vision put into one word ("AB NENR") goes.
        guard fit.isSpaced else { return String(result) }
        var letter = result.makeIterator()
        return String(text.map { $0 == " " ? $0 : letter.next() ?? $0 })
    }

    /// Letters of a stencil face Vision takes for each other, each pair in alphabetical order.
    private static let lookalikes: Set<String> = ["nw", "hn", "mn", "ef", "co", "do", "il"]

    /// `rect` of a page with the bounds `bounds` in the pixels of its picture, `width` pixels wide, rows from the top.
    private static func pixels(of rect: CGRect, on bounds: CGRect, width: CGFloat) -> CGRect {
        let scale = width / bounds.width
        return CGRect(x: (rect.minX - bounds.minX) * scale, y: (bounds.maxY - rect.maxY) * scale, width: rect.width * scale, height: rect.height * scale)
    }

    /// The space between two rectangles, 0 when they touch.
    private static func gap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        hypot(max(a.minX - b.maxX, 0, b.minX - a.maxX), max(a.minY - b.maxY, 0, b.minY - a.maxY))
    }
}

#endif

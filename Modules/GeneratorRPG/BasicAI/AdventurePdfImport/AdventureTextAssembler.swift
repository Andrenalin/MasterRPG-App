// @copyright André Trettin

import CoreGraphics
import Foundation

/// A paragraph or a title of the adventure, in reading order.
struct AdventureTextBlock: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        case paragraph
        /// Text set larger than the body text, or a short bold line that stands alone.
        case heading
        /// A title that is drawn as a picture: there is no text to read. `text` is empty.
        case pictureHeading
    }

    var kind: Kind
    var text: String
    var page: Int
    var bounds: CGRect
    var fontSize: CGFloat
    /// The parts of the paragraph that a column or page break cut off and that were joined to it: where each stands, so the
    /// review can mark all of them.
    var continuations: [AdventureTextBlockPart] = []
}

/// The part of a paragraph that stands in another column or on another page than its start.
struct AdventureTextBlockPart: Sendable, Equatable {
    var page: Int
    var bounds: CGRect
    var text: String
}

/// What the assembly counted on one page, for `AdventureTextValidator`.
struct AdventurePageCounts: Sendable, Equatable {
    var number: Int
    /// Letters and digits of the PDF's own page text.
    var rawLetters: [Character: Int]
    /// Letters and digits of the lines PDFKit handed over.
    var lineLetters: [Character: Int]
    /// Letters and digits of lines left out as running headers, footers and page numbers.
    var droppedLetters: Int
    /// Characters of a symbol font and characters without Unicode value on the page.
    var unreadableCharacters: Int
    var characters: Int
    /// Share of neighbouring lines that stand in the same order in the PDF's own page text.
    var orderAgreement: Double
    var pictureTitleCount: Int
}

struct AdventureAssembly: Sendable, Equatable {
    var blocks: [AdventureTextBlock]
    var pages: [AdventurePageCounts]
    /// The size of the body text.
    var bodySize: CGFloat
    /// Paragraphs that were joined over a column or page break.
    var continuedParagraphs: Int
    /// The running headers and footers that were left out, one entry per kind.
    var removedRunningLines: [String]
}

/// Turns the page layouts of an adventure into blocks of text in reading order: it cleans the
/// lines, leaves out page numbers and running headers, puts the parts of each page in reading
/// order, builds paragraphs and titles from the lines, and joins what a column or page break cut.
enum AdventureTextAssembler {

    static func assemble(_ layouts: [AdventurePageLayout]) -> AdventureAssembly {
        // 1. Clean the lines.
        var cleanedLayouts: [AdventurePageLayout] = []
        var unreadable: [Int: (count: Int, characters: Int)] = [:]
        for layout in layouts {
            var page = layout
            page.lines = []
            var bad = 0
            var all = 0
            for line in layout.lines {
                let cleaned = AdventureTextCleaner.cleaned(line.text)
                bad += cleaned.privateUseCount + cleaned.replacementCount
                all += line.text.count
                guard !cleaned.text.isEmpty else { continue }
                var copy = line
                copy.text = cleaned.text
                page.lines.append(copy)
            }
            unreadable[layout.number] = (bad, all)
            cleanedLayouts.append(page)
        }

        let bodySize = bodyFontSize(of: cleanedLayouts)

        // 2. Leave out page numbers and what every page repeats.
        let running = runningLines(in: cleanedLayouts)
        var kept: [AdventurePageLayout] = []
        var dropped: [Int: Int] = [:]
        for layout in cleanedLayouts {
            var page = layout
            let left = running.indexes[layout.number, default: []]
            page.lines = layout.lines.enumerated().filter { !left.contains($0.offset) }.map(\.element)
            let removed = layout.lines.enumerated().filter { left.contains($0.offset) }.map(\.element.text) + layout.labels.map(\.text)
            dropped[layout.number] = removed.reduce(0) { $0 + AdventureTextCleaner.letterCounts($1).values.reduce(0, +) }
            kept.append(page)
        }

        // 3. Reading order and blocks.
        var blocks: [AdventureTextBlock] = []
        var counts: [AdventurePageCounts] = []
        for (original, page) in zip(cleanedLayouts, kept) {
            let result = blocksOfPage(page, bodySize: bodySize)
            blocks += result.blocks
            let rawText: String = layouts.first { $0.number == page.number }?.rawText ?? ""
            let unreadableCounts = unreadable[page.number] ?? (count: 0, characters: 0)
            let pictureTitles = result.blocks.filter { $0.kind == .pictureHeading }.count
            let agreement = orderAgreement(of: result.orderedLines, rawText: rawText)
            let pageCounts = AdventurePageCounts(
                number: page.number,
                rawLetters: AdventureTextCleaner.letterCounts(rawText),
                lineLetters: letterCounts(of: original.lines.map(\.text) + original.labels.map(\.text)),
                droppedLetters: dropped[page.number] ?? 0,
                unreadableCharacters: unreadableCounts.count,
                characters: unreadableCounts.characters,
                orderAgreement: agreement,
                pictureTitleCount: pictureTitles
            )
            counts.append(pageCounts)
        }

        // 4. What a column or page break cut is one paragraph again.
        let merged = continued(blocks)
        return AdventureAssembly(blocks: merged.blocks, pages: counts, bodySize: bodySize, continuedParagraphs: merged.count, removedRunningLines: running.descriptions)
    }

    // MARK: - Body text

    /// The size most characters are set in.
    static func bodyFontSize(of layouts: [AdventurePageLayout]) -> CGFloat {
        var weights: [CGFloat: Int] = [:]
        for line in layouts.flatMap(\.lines) where line.fontSize > 0 {
            weights[(line.fontSize * 2).rounded() / 2, default: 0] += line.text.count
        }
        // Dictionary order differs from run to run: a tie is decided by the larger size, so the same PDF reads the same.
        return weights.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key ?? 10
    }

    private static func letterCounts(of lines: [String]) -> [Character: Int] {
        var counts: [Character: Int] = [:]
        for line in lines {
            for (character, count) in AdventureTextCleaner.letterCounts(line) {
                counts[character, default: 0] += count
            }
        }
        return counts
    }

    // MARK: - Running lines

    /// How far apart two running headers stand at most, as a share of the page height.
    static let headerHeightTolerance: CGFloat = 0.02

    private struct RunningLines {
        /// Per page number the indexes of the lines to leave out.
        var indexes: [Int: Set<Int>] = [:]
        var descriptions: [String] = []
    }

    /// Page numbers at the edge of a page, lines at the edge that most pages repeat, and chapter tabs.
    private static func runningLines(in layouts: [AdventurePageLayout]) -> RunningLines {
        var result = RunningLines()
        let band: CGFloat = 0.07
        func isAtEdge(_ line: AdventureLayoutLine, _ page: AdventurePageLayout) -> Bool {
            line.bounds.maxY > page.size.height * (1 - band) || line.bounds.minY < page.size.height * band
        }
        func key(_ line: AdventureLayoutLine) -> String {
            line.text.lowercased().replacing(#/\d+/#, with: "#")
        }
        // Where each edge line stands, as a share of the page height: a running header stands at the same height on every
        // page, a line of the text that happens to repeat ("Fortsetzung") does not.
        func height(_ line: AdventureLayoutLine, _ page: AdventurePageLayout) -> CGFloat {
            page.size.height > 0 ? line.bounds.midY / page.size.height : 0
        }
        var heightsWithKey: [String: [(page: Int, height: CGFloat)]] = [:]
        for page in layouts {
            for line in page.lines where isAtEdge(line, page) {
                heightsWithKey[key(line), default: []].append((page.number, height(line, page)))
            }
        }
        let needed = max(2, Int((Double(layouts.count) * 0.5).rounded(.up)))
        var described: Set<String> = []
        for page in layouts {
            for (index, line) in page.lines.enumerated() where isAtEdge(line, page) || line.isUpright {
                // A chapter tab set upright at the side of the page is furniture, repeated or not.
                let here = height(line, page)
                let samePlace = heightsWithKey[key(line), default: []].filter { abs($0.height - here) <= headerHeightTolerance }
                let repeated = layouts.count >= 2 && Set(samePlace.map(\.page)).count >= needed
                guard repeated || line.isUpright || AdventureTextCleaner.isPageNumber(line.text) else { continue }
                result.indexes[page.number, default: []].insert(index)
                if described.insert(key(line)).inserted { result.descriptions.append(line.text) }
            }
        }
        return result
    }

    // MARK: - One page

    private struct PageBlocks {
        var blocks: [AdventureTextBlock] = []
        var orderedLines: [AdventureLayoutLine] = []
    }

    /// A picture below this share of the page height is page furniture, no part of the reading order.
    static let footerShare: CGFloat = 0.07

    private static func blocksOfPage(_ page: AdventurePageLayout, bodySize: CGFloat) -> PageBlocks {
        var result = PageBlocks()
        let bodyLines = page.lines.filter { abs($0.fontSize - bodySize) <= 1 }
        let lineHeight = median(bodyLines.map(\.bounds.height)) ?? bodySize * 1.2
        let pictureStart = page.lines.count
        // A picture in the footer (a logo, a page badge) would cross the gutter of the columns above it.
        let footer = page.size.height * footerShare
        // Read pictures (ids after the pictures) only keep their place in the order.
        let allPictures = page.pictures + page.readPictures
        let items = page.lines.indices.map { AdventureReadingOrder.Item(id: $0, rect: page.lines[$0].bounds) }
            + allPictures.indices.filter { allPictures[$0].maxY > footer }
            .map { AdventureReadingOrder.Item(id: pictureStart + $0, rect: allPictures[$0], isPicture: true) }
        let parts = AdventureReadingOrder.parts(of: items, lineHeight: lineHeight)
        let leading = median(leadings(of: parts, lines: page.lines)) ?? 1.25

        for part in parts {
            var lines: [AdventureLayoutLine] = []
            var sequence: [Entry] = []
            for item in part {
                if item.id < pictureStart {
                    lines.append(page.lines[item.id])
                    sequence.append(.line(page.lines[item.id]))
                } else if item.id < pictureStart + page.pictures.count, isPictureTitle(item.rect, page: page, bodySize: bodySize) {
                    sequence.append(.picture(item.rect))
                }
            }
            result.orderedLines += lines
            result.blocks += blocks(of: sequence, lines: lines, page: page.number, bodySize: bodySize, leading: leading)
        }
        return result
    }

    private enum Entry {
        case line(AdventureLayoutLine)
        case picture(CGRect)
    }

    /// A picture the size of a title in a column: wider than high, not larger than a few lines of
    /// text, not at the very edge of the page (a logo, a page number).
    private static func isPictureTitle(_ rect: CGRect, page: AdventurePageLayout, bodySize: CGFloat) -> Bool {
        rect.height >= bodySize * 0.8
            && rect.height <= bodySize * 4
            && rect.width >= rect.height * 2
            && rect.width <= page.size.width * 0.9
            && rect.minY > page.size.height * 0.05
            && rect.maxY < page.size.height * 0.95
    }

    /// Distance between the baselines of neighbouring lines of one size in units of that size
    /// (the leading), so a page with text in several sizes has a leading for each.
    private static func leadings(of parts: [[AdventureReadingOrder.Item]], lines: [AdventureLayoutLine]) -> [CGFloat] {
        var result: [CGFloat] = []
        for part in parts {
            let ids = part.map(\.id).filter { $0 < lines.count }
            for (first, second) in zip(ids, ids.dropFirst()) {
                let pitch = lines[first].bounds.minY - lines[second].bounds.minY
                let size = lines[first].fontSize
                guard size > 0, abs(size - lines[second].fontSize) < 0.5 else { continue }
                if pitch > size * 0.8, pitch < size * 1.9 { result.append(pitch / size) }
            }
        }
        return result
    }

    private static func median(_ values: [CGFloat]) -> CGFloat? {
        guard !values.isEmpty else { return nil }
        return values.sorted()[values.count / 2]
    }

    // MARK: - Paragraphs and titles of one column

    private static func blocks(of sequence: [Entry], lines: [AdventureLayoutLine], page: Int, bodySize: CGFloat, leading: CGFloat) -> [AdventureTextBlock] {
        var blocks: [AdventureTextBlock] = []
        let columnMinX = lines.map(\.bounds.minX).min() ?? 0
        let columnMaxX = lines.map(\.bounds.maxX).max() ?? 0
        let columnWidth = columnMaxX - columnMinX

        var paragraph: [AdventureLayoutLine] = []
        var heading: [AdventureLayoutLine] = []

        func flush(_ group: inout [AdventureLayoutLine], kind: AdventureTextBlock.Kind) {
            guard let first = group.first else { return }
            let text = group.dropFirst().reduce(first.text) { AdventureTextCleaner.joined($0, $1.text) }
            let bounds = group.dropFirst().reduce(first.bounds) { $0.union($1.bounds) }
            blocks.append(AdventureTextBlock(kind: kind, text: text, page: page, bounds: bounds, fontSize: first.fontSize))
            group = []
        }

        var previous: AdventureLayoutLine?
        var wrappedHeadingLinesLeft = 0
        for (index, entry) in sequence.enumerated() {
            let line: AdventureLayoutLine
            switch entry {
            case .picture(let rect):
                flush(&paragraph, kind: .paragraph)
                flush(&heading, kind: .heading)
                blocks.append(AdventureTextBlock(kind: .pictureHeading, text: "", page: page, bounds: rect, fontSize: 0))
                previous = nil
                continue
            case .line(let value):
                line = value
            }

            let pitch = previous.map { $0.bounds.minY - line.bounds.minY }
            // The distance between two lines of one paragraph, in the size of the line before.
            let typicalPitch = leading * (previous?.fontSize ?? line.fontSize)
            // Type that is smaller than the line before it starts a new block, though the leading of the larger type is wide
            // (a bold room title right under the chapter title).
            let followsLargerType = previous.map { $0.fontSize >= line.fontSize * 1.15 } ?? false
            let hasGapBefore = followsLargerType || (pitch.map { $0 > typicalPitch * 1.3 } ?? true)
            let isLarge = line.fontSize >= bodySize * 1.15

            var isHeading = isLarge
            if wrappedHeadingLinesLeft > 0 {
                // The second or third line of a bold title that did not fit on one line.
                isHeading = true
                wrappedHeadingLinesLeft -= 1
            } else if !isHeading, line.isBold, hasGapBefore, line.text.count <= 90,
               line.fontSize >= bodySize * 0.9,
               !AdventureTextCleaner.startsLowercase(line.text),
               !AdventureTextCleaner.endsSentence(line.text) {
                // A bold line is a title when it stands alone: the line after it starts a new block.
                if case .line(let next)? = sequence[safe: index + 1] {
                    let nextGap = line.bounds.minY - next.bounds.minY > leading * line.fontSize * 1.3
                    isHeading = nextGap || !next.isBold
                } else {
                    isHeading = true
                }
                if !isHeading {
                    let more = wrappedHeadingLines(after: index, of: line, in: sequence, leading: leading)
                    if more > 0 {
                        isHeading = true
                        wrappedHeadingLinesLeft = more
                    }
                }
            }
            // A row of values ("KÖR: 8 AGI: 6 GEI: 6", "21 13 6 4") is no title, however large or bold.
            if isHeading, isValueRow(line.text) { isHeading = false }

            if isHeading {
                flush(&paragraph, kind: .paragraph)
                if let last = heading.last {
                    let continues = abs(last.fontSize - line.fontSize) <= 1 && last.isBold == line.isBold
                        && (pitch ?? .infinity) <= max(line.fontSize, last.fontSize) * 1.6
                    if !continues { flush(&heading, kind: .heading) }
                }
                heading.append(line)
            } else {
                flush(&heading, kind: .heading)
                if let last = paragraph.last, startsNewParagraph(line, after: last, pitch: pitch ?? 0, typicalPitch: typicalPitch, columnMinX: columnMinX, columnWidth: columnWidth) {
                    flush(&paragraph, kind: .paragraph)
                }
                paragraph.append(line)
            }
            previous = line
        }
        flush(&paragraph, kind: .paragraph)
        flush(&heading, kind: .heading)
        return blocks
    }

    /// A bold title in a narrow column wraps ("6 Brunnenschacht und Hyänen-" / "zwinger"): the bold line at `index` goes on
    /// in at most `maximumHeadingLines - 1` more bold lines of its size that follow without a gap, and then a gap or a line
    /// that is not bold comes. How many lines go on; 0 when `line` is not the start of such a title (a bold lead-in of a
    /// paragraph goes on in plain text after one line, a bold list or stat block does not end).
    private static func wrappedHeadingLines(
        after index: Int, of line: AdventureLayoutLine, in sequence: [Entry], leading: CGFloat
    ) -> Int {
        var last = line
        var count = 0
        while count < maximumHeadingLines - 1, case .line(let next)? = sequence[safe: index + 1 + count],
              next.isBold, abs(next.fontSize - line.fontSize) <= 1,
              last.bounds.minY - next.bounds.minY <= leading * last.fontSize * 1.3,
              !AdventureTextCleaner.endsSentence(last.text), next.text.count <= 90 {
            count += 1
            last = next
            guard case .line(let after)? = sequence[safe: index + 1 + count] else { return count }
            let gap = last.bounds.minY - after.bounds.minY > leading * last.fontSize * 1.3
            if gap || !after.isBold { return count }
        }
        return 0
    }

    private static let maximumHeadingLines = 3

    private static func startsNewParagraph(_ line: AdventureLayoutLine, after last: AdventureLayoutLine, pitch: CGFloat, typicalPitch: CGFloat, columnMinX: CGFloat, columnWidth: CGFloat) -> Bool {
        if pitch > typicalPitch * 1.3 { return true }
        if bulletPrefixes.contains(where: { line.text.hasPrefix($0) }) { return true }
        // A short last line that ends a sentence, or an indented first line.
        if columnWidth > 0, last.bounds.width < columnWidth * 0.75, AdventureTextCleaner.endsSentence(last.text) { return true }
        if line.bounds.minX > columnMinX + line.fontSize * 0.8, last.bounds.minX <= columnMinX + 1 { return true }
        return false
    }

    private static let bulletPrefixes = ["• ", "– ", "- ", "▪ ", "· ", "* "]

    // MARK: - Joining what was cut

    /// A paragraph that stops without an end of sentence and is followed by one that starts in
    /// lowercase is one paragraph that a column or page break cut; so is one that stops in a word cut
    /// at its hyphen ("Blutechsen-" and "Zauberer").
    private static func continued(_ blocks: [AdventureTextBlock]) -> (blocks: [AdventureTextBlock], count: Int) {
        var result: [AdventureTextBlock] = []
        var count = 0
        for block in blocks {
            if block.kind == .paragraph, let last = result.last, last.kind == .paragraph,
               !AdventureTextCleaner.endsSentence(last.text),
               AdventureTextCleaner.startsLowercase(block.text) || endsInCutWord(last.text) && block.text.first?.isLetter == true {
                result[result.count - 1].text = AdventureTextCleaner.joined(last.text, block.text)
                result[result.count - 1].continuations += [AdventureTextBlockPart(page: block.page, bounds: block.bounds, text: block.text)] + block.continuations
                count += 1
            } else {
                result.append(block)
            }
        }
        return (result, count)
    }

    /// The text ends in a letter and a hyphen: a word the break cut.
    private static func endsInCutWord(_ text: String) -> Bool {
        guard let last = text.last, "-\u{2010}\u{2011}".contains(last) else { return false }
        return text.dropLast().last?.isLetter == true
    }

    /// A row of a stat block: no more letters than digits, or two labels ("KÖR:") and a number, also
    /// when OCR cut the row after a label ("KÖR: 5 AGI:").
    static func isValueRow(_ text: String) -> Bool {
        let letters = text.filter(\.isLetter).count
        let digits = text.filter(\.isNumber).count
        if digits > 0, letters <= digits { return true }
        return digits > 0 && text.matches(of: #/\p{L}+:/#).count >= 2
    }

    // MARK: - Order check

    /// Share of neighbouring lines whose texts stand in the same order in the PDF's page text.
    /// A guide, not a verdict: a PDF can store a page in an order that is not the reading order.
    private static func orderAgreement(of lines: [AdventureLayoutLine], rawText: String) -> Double {
        let raw = Array(AdventureTextCleaner.cleaned(rawText).text.lowercased().filter { $0.isLetter || $0.isNumber })
        guard !raw.isEmpty else { return 1 }
        let rawString = String(raw)
        var positions: [Int] = []
        for line in lines {
            let key = String(line.text.lowercased().filter { $0.isLetter || $0.isNumber })
            guard key.count >= 12, let range = rawString.range(of: key) else { continue }
            positions.append(rawString.distance(from: rawString.startIndex, to: range.lowerBound))
        }
        guard positions.count >= 2 else { return 1 }
        let ordered = zip(positions, positions.dropFirst()).count { $0 < $1 }
        return Double(ordered) / Double(positions.count - 1)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

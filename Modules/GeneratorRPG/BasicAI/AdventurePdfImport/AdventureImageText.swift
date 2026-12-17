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
        // The heading of a level set in the type of the body ("ERSTE ETAGE", read "ERSTE ETABE" at 11 pt over a body of 10.9 pt) is
        // a title: capitals that name a level are no body text.
        if isCapitals, text.split(separator: " ").count >= 2, AdventureLevelName.label(from: text) != nil,
           line.bounds.height >= bodyHeight * levelHeadingHeightFactor { return true }
        let factor = isCapitals ? capitalsHeightFactor : mixedHeightFactor
        return line.bounds.height >= bodyHeight * factor
    }

    /// A heading in capitals of two words or more that names a level is at least this much higher than the body text.
    static let levelHeadingHeightFactor: CGFloat = 0.95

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
    static func isText(_ line: Recognized, pageSize: CGSize, knownLetters: String, pictures: [CGRect] = []) -> Bool {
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
        // A name on a picture is a label of it even where the text has the same words ("Friedhof von Crimlak" on the map, and
        // in the paragraph about it): the picture is where Vision reads it, not the text layer a second time.
        if isOn(line, pictures: pictures) { return true }
        let folded = foldedLetters(text)
        return !(folded.count >= minimumDuplicateLetters && knownLetters.contains(folded))
    }

    /// Whether the middle of `line` lies on one of `pictures`.
    static func isOn(_ line: Recognized, pictures: [CGRect]) -> Bool {
        let center = CGPoint(x: line.bounds.midX, y: line.bounds.midY)
        return pictures.contains { $0.contains(center) }
    }

    /// `text` without the ornaments Vision reads at the edges of lettering on a picture ("@Friedhof»").
    static func trimmedOrnaments(_ text: String) -> String {
        // Only decoration: the colon of "KÖR:", the stops and brackets of a stat block or a key stay.
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ":;.,()+-–%'’!?/")).inverted)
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

    /// The words of the text layer (`foldedLetters`) of at least `minimumLetters`, for `rejoined` and `replaced`.
    static func knownWords(_ text: String, minimumLetters: Int = minimumKnownWordLetters) -> Set<String> {
        Set(text.split { !$0.isLetter }.map { foldedLetters(String($0)) }.filter { $0.count >= minimumLetters })
    }

    /// A word of the text layer has at least this many letters to mend a reading.
    static let minimumKnownWordLetters = 6

    /// `text` with the words that Vision read apart ("LUFTE LEMENTARDIENER") put together again: two
    /// neighbouring words are one when together they are a word of the text layer and one of them is not.
    static func rejoined(_ text: String, knownWords: Set<String>) -> String {
        var words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var index = 0
        while index + 1 < words.count {
            let first = words[index]
            let second = words[index + 1]
            let joined = foldedLetters(first + second)
            if first.allSatisfy(\.isLetter), second.allSatisfy(\.isLetter), knownWords.contains(joined),
               !knownWords.contains(foldedLetters(first)) || !knownWords.contains(foldedLetters(second)) {
                words[index] = first + second
                words.remove(at: index + 1)
            } else {
                index += 1
            }
        }
        return words.joined(separator: " ")
    }

    /// `text` with each word that Vision misread in one letter ("DAGHGESCHOSS") written as the text layer
    /// has it (`AdventureOcrVocabulary`), in the case Vision read.
    static func mended(_ text: String, vocabulary: AdventureOcrVocabulary) -> String {
        text.split(separator: " ", omittingEmptySubsequences: false).map { token -> String in
            let word = String(token)
            guard let start = word.firstIndex(where: \.isLetter), let end = word.lastIndex(where: \.isLetter) else { return word }
            let core = String(word[start...end])
            guard core.allSatisfy(\.isLetter), let known = vocabulary.correction(of: core) else { return word }
            let cased: String
            if core.allSatisfy({ !$0.isLowercase }) {
                cased = known.uppercased()
            } else if core.first?.isUppercase == true {
                cased = known.prefix(1).uppercased() + known.dropFirst().lowercased()
            } else {
                cased = known.lowercased()
            }
            return String(word[..<start]) + cased + String(word[word.index(after: end)...])
        }.joined(separator: " ")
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
        let documentText = layouts.map(\.rawText).joined(separator: "\n")
        let known = knownWords(documentText)
        let vocabulary = AdventureOcrVocabulary(documentText)
        let merged = layouts.map { layout -> AdventurePageLayout in
            guard let result = byNumber[layout.number] else { return layout }
            var page = layout
            let knownLetters = foldedLetters(layout.rawText)
            let pictures = regions(of: layout)
            // Vision reads the cells of a table ("KÖR:", "5", "AGI:") as lines of their own: they are
            // put into rows like the words of the text layer.
            var fragments: [PdfLayerWord] = []
            for line in result.uncovered {
                if isTitle(line, bodyHeight: bodyHeight, pageSize: layout.size) {
                    let size = bodyFontSize * max(leastTitleFactor, line.bounds.height / bodyHeight)
                    var text = mended(rejoined(cleaned(line.text), knownWords: known), vocabulary: vocabulary)
                    // A level heading read with a slip ("ERSTE ETABE") is written as the level it is.
                    if text.filter(\.isLetter).allSatisfy(\.isUppercase), let level = AdventureLevelName.label(from: text) {
                        text = level.name.uppercased()
                    }
                    page.lines.append(AdventureLayoutLine(text: text, bounds: line.bounds, fontSize: size, isBold: true, isItalic: false))
                    let center = CGPoint(x: line.bounds.midX, y: line.bounds.midY)
                    page.readPictures += page.pictures.filter { $0.contains(center) }
                    page.pictures.removeAll { $0.contains(center) }
                    titleCount += 1
                } else if isText(line, pageSize: layout.size, knownLetters: knownLetters, pictures: pictures) {
                    let raw = isOn(line, pictures: pictures) ? trimmedOrnaments(line.text) : line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    let text = withStatFigures(AdventureStatBlockLabelMender.mended(
                        mended(rejoined(raw, knownWords: known), vocabulary: vocabulary), knownWords: known
                    ))
                    fragments.append(PdfLayerWord(text: text, rect: line.bounds, fontSize: bodyFontSize, isBold: false, isItalic: false))
                    textLineCount += 1
                }
            }
            page.lines += rows(of: fragments, in: layout)
            return page
        }
        return (merged, titleCount, textLineCount)
    }

    /// The fragments as lines: those that are labels of a picture (`AdventurePictureLabels`: the
    /// numbers on a map) each a line of its own, the rest put into rows like the words of the text
    /// layer, so the cells of a table read as rows.
    static func rows(of fragments: [PdfLayerWord], in layout: AdventurePageLayout) -> [AdventureLayoutLine] {
        let single = fragments.map { fragment in
            AdventureLayoutLine(text: fragment.text, bounds: fragment.rect, fontSize: fragment.fontSize, isBold: false, isItalic: false)
        }
        var probe = layout
        probe.lines = layout.lines + single
        probe.labels = []
        let labels = AdventurePictureLabels.separated(probe).labels
        let isLabel = { (line: AdventureLayoutLine) in labels.contains { $0.bounds == line.bounds && $0.text == line.text } }
        let rest = fragments.indices.filter { !isLabel(single[$0]) }.map { fragments[$0] }
        let rows = PdfLayerLines.lines(of: rest, boxes: layout.boxes).map { row in
            var line = row
            line.isBold = isCapitalRow(row.text)
            return line
        }
        return single.filter(isLabel) + rows
    }

    /// A row in capitals of three words or more ("MOD. ERKENNTNISSE AUS DEN UNTERLAGEN"): the title of a
    /// table or a section that Vision read in body height, so it is a bold line. No row of values.
    static func isCapitalRow(_ text: String) -> Bool {
        let letters = text.filter(\.isLetter)
        let words = text.split(separator: " ").filter { $0.contains(where: \.isLetter) }
        return letters.count >= minimumCapitalRowLetters && words.count >= 3 && !letters.contains(where: \.isLowercase)
            && !AdventureTextAssembler.isValueRow(text)
    }

    /// A row in capitals has at least this many letters to be a title.
    static let minimumCapitalRowLetters = 12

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

    // MARK: - Regions read on their own

    /// A picture or box is read on its own when it covers at least this share of the page…
    static let minimumRegionShare: CGFloat = 0.015
    /// …and at most this share (a page-sized background is the page).
    static let maximumRegionShare: CGFloat = 0.7
    /// Pixels per point a region is read at: Vision reads the small type of a stat block picture
    /// right at this scale, and drops or garbles lines of it on the whole page (about 2 pixels a point).
    static let regionPixelsPerPoint: CGFloat = 4.3
    /// Longest side of a region's picture, in pixels.
    static let maximumRegionSide: CGFloat = 3000

    /// The pictures and boxes of `layout` that are read on their own, largest first; one inside
    /// another is read with it.
    static func regions(of layout: AdventurePageLayout) -> [CGRect] {
        let pageArea = layout.size.width * layout.size.height
        guard pageArea > 0 else { return [] }
        let candidates = (layout.images + layout.boxes)
            .filter { rect in
                let share = rect.width * rect.height / pageArea
                return share >= minimumRegionShare && share <= maximumRegionShare
            }
            .sorted { $0.width * $0.height > $1.width * $1.height }
        var regions: [CGRect] = []
        for candidate in candidates where !regions.contains(where: { $0.insetBy(dx: -2, dy: -2).contains(candidate) }) {
            regions.append(candidate)
        }
        return regions
    }

    /// `lines` with those whose middle lies in `region` replaced by `regionLines`, the lines read from
    /// the region alone. Where both readings have the same line, the page's reading stays when more of
    /// its words are words of the text layer (`knownWords`, 4 letters or more): Vision reads large
    /// type better on the whole page ("ERSTE ETAGE", in the region "ERSTE ETABE").
    static func replaced(_ lines: [Recognized], in region: CGRect, with regionLines: [Recognized], knownWords: Set<String> = []) -> [Recognized] {
        var result = lines.filter { !region.contains(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY)) }
        let inside = lines.filter { region.contains(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY)) }
        for line in regionLines {
            let same = inside.filter { isSameLine($0.bounds, line.bounds) }
            if same.count == 1, let page = same.first, knownCount(page.text, knownWords) > knownCount(line.text, knownWords) {
                result.append(page)
            } else {
                result.append(line)
            }
        }
        return result
    }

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

    /// `recognized` with the display lines (the headings that the text layer lacks) read again each in its own crop. A page read as a
    /// whole at about two pixels a point cuts a line of heavy display type short or misreads a letter; the same line alone at 4.3
    /// pixels a point is read right.
    static func rereadDisplayLines(
        _ recognized: [Recognized], page: PDFPage, layout: AdventurePageLayout, knownWords: Set<String>
    ) async throws -> [Recognized] {
        let bounds = page.bounds(for: .mediaBox)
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

    /// Two readings of one line: each covers most of the other.
    private static func isSameLine(_ first: CGRect, _ second: CGRect) -> Bool {
        let shared = first.intersection(second)
        guard !shared.isNull, shared.width > 0, shared.height > 0 else { return false }
        let area = shared.width * shared.height
        return area >= first.width * first.height * 0.5 && area >= second.width * second.height * 0.5
    }

    /// How many words of `text` are known.
    private static func knownCount(_ text: String, _ knownWords: Set<String>) -> Int {
        text.split { !$0.isLetter }.filter { knownWords.contains(foldedLetters(String($0))) }.count
    }
}

/// The words of a PDF's text layer, to mend the words Vision misread in one letter.
struct AdventureOcrVocabulary: Sendable {
    /// Folded word → the word as the text layer writes it.
    private var spelling: [String: String] = [:]
    /// A folded word with one letter left open ("da?hgeschoss") → the folded words it stands for.
    private var masks: [String: Set<String>] = [:]

    /// A word is mended only with this many letters or more.
    static let minimumLetters = 5

    /// The words as the text layer writes them, in lower case: a word that is one of them is right as it is.
    private var written: Set<String> = []

    init(_ text: String) {
        for token in text.split(whereSeparator: { !$0.isLetter }) {
            let folded = AdventureImageText.foldedLetters(String(token))
            if folded.count >= Self.minimumLetters { written.insert(token.lowercased()) }
            guard folded.count >= Self.minimumLetters, spelling[folded] == nil else { continue }
            spelling[folded] = String(token)
            for mask in Self.masks(of: folded) { masks[mask, default: []].insert(folded) }
        }
    }

    /// The word of the text layer that `word` (letters only) is a misreading of: `word` is no word of
    /// the text layer and exactly one of its words differs from it in one letter, not the last one
    /// (that is another form of the word: "deformierter", "deformierten"). `nil` otherwise.
    func correction(of word: String) -> String? {
        let folded = AdventureImageText.foldedLetters(word)
        guard folded.count >= Self.minimumLetters else { return nil }
        if let known = spelling[folded] {
            // The word is a word of the text layer; Vision may have lost its umlaut ("Ubersichtskarte" for "Übersichtskarte").
            let lost = !written.contains(word.lowercased()) && word.lowercased() == folded
            return lost ? known : nil
        }
        var candidates: Set<String> = []
        for mask in Self.masks(of: folded).dropLast() { candidates.formUnion(masks[mask] ?? []) }
        // A letter Vision added ("Kohllesenke" for "Kohlesenke"): the word without one of its letters is a word of the text layer.
        if folded.count >= Self.minimumLettersToDrop {
            let letters = Array(folded)
            // Not the last letter: that is another form of the word ("Tavernen", "Taverne").
            for index in letters.indices.dropLast() {
                var shorter = letters
                shorter.remove(at: index)
                if spelling[String(shorter)] != nil { candidates.insert(String(shorter)) }
            }
        }
        guard candidates.count == 1, let only = candidates.first else { return nil }
        return spelling[only]
    }

    /// A word with a letter too many is mended only with this many letters or more.
    static let minimumLettersToDrop = 7

    private static func masks(of word: String) -> [String] {
        let letters = Array(word)
        return letters.indices.map { index in
            var masked = letters
            masked[index] = "?"
            return String(masked)
        }
    }
}

#if !os(tvOS)

import PDFKit

extension AdventureImageText {
    /// `line` (0...1 of the picture of `area`) in page coordinates.
    static func placed(_ line: PdfRecognizedLine, in area: CGRect) -> Recognized {
        Recognized(
            text: line.text,
            bounds: CGRect(
                x: area.minX + line.rect.minX * area.width,
                y: area.minY + line.rect.minY * area.height,
                width: line.rect.width * area.width,
                height: line.rect.height * area.height
            ),
            confidence: line.confidence
        )
    }

    /// `recognized` with the values of the stat blocks of the pictures that Vision lost: a label with no value after it gets the
    /// value read from a crop that holds the label and the room beside it (Vision reads a lone "o" or digit only with something
    /// beside it), and a number Vision is unsure of is read again in a crop with room around it, at two scales.
    static func rereadStatValues(_ recognized: [Recognized], page: PDFPage, layout: AdventurePageLayout) async throws -> [Recognized] {
        let pictureRegions = regions(of: layout)
        guard !pictureRegions.isEmpty else { return recognized }
        let bounds = page.bounds(for: .mediaBox)
        var updated = recognized
        var added: [Recognized] = []
        for (index, line) in recognized.enumerated() where isOn(line, pictures: pictureRegions) {
            try Task.checkCancellation()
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

    /// Longest side of the picture Vision reads, in pixels.
    static let recognitionSide: CGFloat = 1800

    /// Reads `page`: every page, as the second pass after the text layer, so no text a page draws
    /// in another way (a title as a picture, a stat block as outlines, text on a map) is missed. The
    /// whole page is read first, then each picture and box (`regions(of:)`) on its own at a larger
    /// scale; its lines take the place of the whole page's lines there.
    /// `nil` when the page cannot be rendered. `PDFPage` is not `Sendable`: call it where the document lives.
    static func read(page: PDFPage, layout: AdventurePageLayout) async throws -> PageResult? {
        guard let image = PdfPageImage.render(page, longSide: recognitionSide) else { return nil }
        let bounds = page.bounds(for: .mediaBox)
        var recognized = try await PdfTextRecognizer.lines(in: image, quality: .accurate).map { placed($0, in: bounds) }
        let known = knownWords(layout.rawText, minimumLetters: 4)
        for region in regions(of: layout) {
            try Task.checkCancellation()
            let area = region.intersection(bounds)
            guard !area.isNull, area.width > 0, area.height > 0 else { continue }
            let side = min(max(area.width, area.height) * regionPixelsPerPoint, maximumRegionSide)
            guard let picture = PdfPageImage.render(page, longSide: side, region: area) else { continue }
            let lines = try await PdfTextRecognizer.lines(in: picture, quality: .accurate).map { placed($0, in: area) }
            recognized = replaced(recognized, in: area, with: lines, knownWords: known)
        }
        recognized = try await rereadDisplayLines(recognized, page: page, layout: layout, knownWords: known)
        recognized = try await rereadStatValues(recognized, page: page, layout: layout)
        return result(number: layout.number, size: layout.size, recognized: recognized, layerLines: layout.lines.map(\.bounds))
    }
}

#endif

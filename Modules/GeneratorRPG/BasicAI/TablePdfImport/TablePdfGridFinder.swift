// @copyright André Trettin

import CoreGraphics
import Foundation

/// A dice table as one page prints it: the column of rolls, what each roll gives, the die and the
/// titles above. Not yet checked or ordered; see `TablePdfValidator`.
struct TablePdfDraft: Sendable, Equatable {
    struct Row: Sendable, Equatable {
        var range: ClosedRange<Int>
        var content: String
    }

    var page: Int
    /// The title above the header ("BEUTETABELLE A"), as printed.
    var title: String?
    /// The header of the column that holds the results ("MÜNZEN"), as printed.
    var header: String?
    /// The die of the header ("W20", "5W20"), as printed.
    var die: String?
    var rows: [Row]
    /// Where the table stands on the page: from the key column to the last line of the last row.
    var bounds: CGRect
    /// Where the column of rolls stands (to tell a continuation on the next page).
    var keyColumn: ClosedRange<CGFloat>
    /// The size of the type of the rows.
    var bodySize: CGFloat
    /// The title above a table that has neither title nor header (`TablePdfTitleFinder`). Not part of what tells
    /// whether a table goes on in the next part.
    var caption: String?
}

/// Finds dice tables in the words of a page by where the words stand.
///
/// A dice table has a column of rolls (`1`, `2`, `3` … or `1-5`, `6-10` …) with the results to the
/// right of it. The rolls stand in one column, one under the other, in the order of the die, with
/// nothing else of the page between them (a list of numbered headings has paragraphs between its
/// numbers, and those paragraphs start under the number). Each row is the text to the right of its
/// roll up to the next roll; a row of several lines is one row. Tables side by side are told apart
/// by their roll columns.
enum TablePdfGridFinder {
    /// A roll column holds at least this many rolls, or two when a die stands above it.
    static let minimumRows = 3
    static let minimumRowsWithDie = 2
    /// Consecutive rolls are at most this many line heights apart.
    static let maximumRowGap: CGFloat = 12
    /// A gap this many times the usual pitch of a column's rows, with rolls skipped, ends the column.
    static let maximumPitchJump: CGFloat = 4
    /// A line after the last roll belongs to its row when it is this close, in line pitches.
    static let tailGap: CGFloat = 1.5
    /// A roll column is one when this share of the rolls has text to the right.
    static let minimumFilledShare = 0.7
    /// Words over the roll column between its rolls: at most this share of the rolls.
    static let maximumIntruderShare = 0.1

    struct Key {
        var range: ClosedRange<Int>
        var word: TablePdfWord
    }

    struct Line {
        var words: [TablePdfWord]
        var midY: CGFloat
        var minX: CGFloat { words.map(\.rect.minX).min() ?? 0 }
        var maxX: CGFloat { words.map(\.rect.maxX).max() ?? 0 }
        var height: CGFloat { words.map(\.rect.height).max() ?? 0 }
        var rect: CGRect { words.dropFirst().reduce(words[0].rect) { $0.union($1.rect) } }
    }

    /// A column of rolls that passed the checks, with what is around it.
    struct Column {
        var keys: [Key]
        var minX: CGFloat { keys.map(\.word.rect.minX).min() ?? 0 }
        var maxX: CGFloat { keys.map(\.word.rect.maxX).max() ?? 0 }
        var top: CGFloat { keys.map(\.word.rect.maxY).max() ?? 0 }
        var bottom: CGFloat { keys.map(\.word.rect.minY).min() ?? 0 }
        /// The distance of two rolls (the median).
        var pitch: CGFloat {
            let pitches = zip(keys, keys.dropFirst()).map { $0.word.midY - $1.word.midY }.sorted()
            return pitches.isEmpty ? (keys.first?.word.rect.height ?? 8) * 1.5 : pitches[pitches.count / 2]
        }
    }

    static func drafts(on page: TablePdfPageWords) -> [TablePdfDraft] {
        let words = page.words
        let candidates = words.compactMap { word in TablePdfRollKey.range(of: word.text).map { Key(range: $0, word: word) } }
        guard candidates.count >= minimumRowsWithDie else { return [] }
        // Only a column that has a die over it or enough rolls is a table; the others (numbers of the text that happen
        // to line up) must not limit the width of the real tables.
        var runs = rollRuns(from: candidates).map(withoutLargeNumbers)
        if page.isRecognized { runs = runs.map { withFirstRoll($0, words: words) } }
        let columns = runs.compactMap { column(of: $0, words: words) }.filter { column in
            column.keys.count >= minimumRows
                || header(above: column, words: words, keyRects: Set(column.keys.map(\.word.rect)), rightLimit: .greatestFiniteMagnitude, pitch: column.pitch).die != nil
        }
        var drafts: [TablePdfDraft] = []
        for (index, column) in columns.enumerated() {
            let others = columns.enumerated().filter { $0.offset != index }.map(\.element)
            if let draft = draft(of: column, words: words, otherColumns: others, page: page) { drafts.append(draft) }
        }
        return drafts.sorted { ($0.bounds.maxY, -$0.bounds.minX) > ($1.bounds.maxY, -$1.bounds.minX) }
    }

    /// The roll "18+" one row below `last`, the rest of the die: a picture's reading often gives its plus as "÷".
    static func openRoll(below last: Key, words: [TablePdfWord], pitch: CGFloat, upTo dieMaximum: Int) -> Key? {
        let from = last.range.upperBound + 1
        guard from <= dieMaximum, let word = words.first(where: { word in
            abs(word.midY - (last.word.midY - pitch)) <= pitch * 0.4 && abs(word.rect.midX - last.word.rect.midX) <= last.word.rect.height * 2
                && (word.text == "\(from)+" || word.text == "\(from)÷")
        }) else { return nil }
        return Key(range: from...dieMaximum, word: word)
    }

    /// `run` without numbers far higher than the others: the page number below a table, or the number of a large
    /// heading above it, counts on like a roll.
    static func withoutLargeNumbers(_ run: [Key]) -> [Key] {
        let heights = run.map(\.word.rect.height).sorted()
        guard !heights.isEmpty else { return run }
        return run.filter { $0.word.rect.height <= heights[heights.count / 2] * 2 }
    }

    /// `run` with the roll 1 added when it starts at 2 and a row of text stands one step above it with nothing in the
    /// column: the reading of a picture drops a lone "1", and the row above it would then hide the die over the column.
    static func withFirstRoll(_ run: [Key], words: [TablePdfWord]) -> [Key] {
        guard run.count >= minimumRows, let first = run.first, first.range.lowerBound == 2 else { return run }
        let pitch = first.word.midY - run[1].word.midY
        let height = first.word.rect.height
        guard pitch > height * 0.5 else { return run }
        let row = words.filter { abs($0.midY - first.word.midY - pitch) <= height * 0.7 }
        let column = first.word.rect.insetBy(dx: -height, dy: 0)
        let isEmpty = !row.contains { $0.rect.maxX > column.minX && $0.rect.minX < column.maxX }
        let hasText = row.contains { $0.rect.minX >= column.maxX && $0.rect.minX < column.maxX + pitch * 4 }
        guard isEmpty, hasText else { return run }
        var word = first.word
        word.text = "1"
        word.rect = word.rect.offsetBy(dx: 0, dy: pitch)
        return [Key(range: 1...1, word: word)] + run
    }

    // MARK: - Columns of rolls

    /// Runs of rolls that stand one under the other and count up, from the three ways numbers
    /// line up in a column (left edges, centres, right edges). A run is accepted once: the longest wins.
    static func rollRuns(from candidates: [Key]) -> [[Key]] {
        var runs: [[Key]] = []
        let alignments: [(TablePdfWord) -> CGFloat] = [{ $0.rect.minX }, { $0.rect.midX }, { $0.rect.maxX }]
        for alignment in alignments {
            let sorted = candidates.sorted { alignment($0.word) < alignment($1.word) }
            var cluster: [Key] = []
            func flush() {
                if cluster.count >= 2 { runs += risingRuns(of: cluster) }
                cluster = []
            }
            for key in sorted {
                if let last = cluster.last, alignment(key.word) - alignment(last.word) > max(3, key.word.rect.height * 0.45) { flush() }
                cluster.append(key)
            }
            flush()
        }
        var accepted: [[Key]] = []
        for run in runs.sorted(by: { $0.count > $1.count }) {
            let used = run.filter { key in accepted.contains { $0.contains { $0.word.rect == key.word.rect } } }.count
            if Double(used) < Double(run.count) / 2 { accepted.append(run) }
        }
        return accepted
    }

    /// The keys of one vertical cluster, top to bottom, cut into runs that count up. A key that does not
    /// fit but is followed by one that does is skipped (a number of the text that stands in the column).
    private static func risingRuns(of cluster: [Key]) -> [[Key]] {
        let keys = cluster.sorted { $0.word.midY > $1.word.midY }
        var runs: [[Key]] = []
        var run: [Key] = []
        // Rolls are skipped across a gap far wider than the rows so far: the numbers of the table below, not of this one.
        func isAnotherTable(_ key: Key, after last: Key) -> Bool {
            guard run.count >= minimumRows, key.range.lowerBound > last.range.upperBound + 1 else { return false }
            let pitches = zip(run, run.dropFirst()).map { $0.word.midY - $1.word.midY }.sorted()
            return last.word.midY - key.word.midY > pitches[pitches.count / 2] * maximumPitchJump
        }
        func fits(_ key: Key, after last: Key) -> Bool {
            key.range.lowerBound > last.range.upperBound
                && last.word.midY - key.word.midY <= maximumRowGap * max(last.word.rect.height, key.word.rect.height)
                && !isAnotherTable(key, after: last)
        }
        var index = 0
        while index < keys.count {
            let key = keys[index]
            if let last = run.last {
                if fits(key, after: last) {
                    run.append(key)
                } else if index + 1 < keys.count, fits(keys[index + 1], after: last) {
                    // skipped
                } else {
                    runs.append(run)
                    run = [key]
                }
            } else {
                run = [key]
            }
            index += 1
        }
        if !run.isEmpty { runs.append(run) }
        return runs.filter { $0.count >= minimumRowsWithDie }
    }

    /// The run as a column when the page around it looks like a table: most rolls have text to
    /// their right, and nothing else stands in the column between them.
    private static func column(of run: [Key], words: [TablePdfWord]) -> Column? {
        // A page of numbers makes many candidate columns, each compared with every word: a cancelled import stops here.
        guard !Task.isCancelled else { return nil }
        let column = Column(keys: run)
        let height = run.map(\.word.rect.height).max() ?? 8
        let keyRects = Set(run.map(\.word.rect))
        // Text to the right of the roll on its row.
        let filled = run.filter { key in
            words.contains { word in
                !keyRects.contains(word.rect) && word.rect.minX >= key.word.rect.maxX - 0.5
                    && abs(word.midY - key.word.midY) <= height * 0.7
            }
        }.count
        guard Double(filled) >= Double(run.count) * minimumFilledShare else { return nil }
        // Words that stand over the column between the first and the last roll are no table.
        let intruders = words.filter { word in
            !keyRects.contains(word.rect)
                && word.rect.maxX > column.minX + 0.5 && word.rect.minX < column.maxX - 0.5
                && word.midY < column.top && word.midY > column.bottom
                && !run.contains { abs($0.word.midY - word.midY) <= height * 0.5 }
        }
        // A word that continues a roll's own row (the roll column is wide and the text starts under it) is not an intruder:
        // only words on their own line count.
        // Counted only up to the limit: each intruder is compared with every word of the page.
        let allowed = Double(run.count) * maximumIntruderShare
        var ownLine = 0
        for word in intruders where !words.contains(where: { other in other.rect != word.rect && other.rect.minX < column.minX - 0.5 && abs(other.midY - word.midY) <= height * 0.5 }) {
            ownLine += 1
            if Double(ownLine) > allowed { return nil }
        }
        return column
    }

    // MARK: - One table

    private static func draft(of column: Column, words: [TablePdfWord], otherColumns: [Column], page: TablePdfPageWords) -> TablePdfDraft? {
        var keys = column.keys
        let keyHeight = keys.map(\.word.rect.height).max() ?? 8
        let keyRects = Set(keys.map(\.word.rect))
        let bodySize = keys.map(\.word.size).max() ?? keyHeight
        let pitch = column.pitch

        // Where the text of the table ends on the right: the border the page draws around its cells, or
        // the next table to the right that shares rows with it.
        var rightLimit = otherColumns
            .filter { $0.minX > column.maxX && min($0.top, column.top) - max($0.bottom, column.bottom) > 0 }
            .map(\.minX).min() ?? .greatestFiniteMagnitude
        if let border = drawnRightEdge(of: column, shapes: page.shapes) { rightLimit = min(rightLimit, border + 1) }

        let head = header(above: column, words: words, keyRects: keyRects, rightLimit: rightLimit, pitch: pitch)
        guard keys.count >= minimumRows || head.die != nil else { return nil }
        let dieMaximum = head.die.flatMap(TablePdfValidator.parse(die:)).map { $0.count * $0.sides }
        if page.isRecognized, let last = keys.last, let dieMaximum, let open = openRoll(below: last, words: words, pitch: pitch, upTo: dieMaximum) {
            keys.append(open)
        }

        // Sizes read from a picture are only as exact as the height of each line.
        let displayRatio: CGFloat = page.isRecognized ? 1.6 : 1.25
        // Word boxes read from a picture reach a little into the column beside them.
        let textStart = column.maxX - (page.isRecognized ? keyHeight * 0.5 : 0.5)
        let content = words.filter { word in
            !keyRects.contains(word.rect) && !head.used.contains(word.rect)
                && word.rect.minX >= textStart && word.rect.maxX <= rightLimit
                // Display type (a title) is no row.
                && (word.size == 0 || word.size <= bodySize * displayRatio || bodySize == 0)
        }
        // Lines of the content below the head of the first row, top to bottom.
        let firstKeyY = keys.first?.word.midY ?? 0
        let top = firstKeyY + pitch * 1.2
        // A bold line over a first row that is plain is a title, not the start of that row.
        let isFirstRowPlain = content.contains { abs($0.midY - firstKeyY) <= keyHeight * 0.7 && !$0.isBold }
        let lines = lines(of: content.filter { $0.midY <= top && !(isFirstRowPlain && $0.isBold && $0.midY > firstKeyY + keyHeight * 0.7) })
        guard !lines.isEmpty else { return nil }

        // Lines from the first roll's neighbourhood to the end of the last row.
        let lastKeyY = keys.last?.word.midY ?? 0
        let linePitch = medianPitch(of: lines.map(\.midY)) ?? pitch
        var rowLines: [Line] = []
        for line in lines {
            if line.midY < lastKeyY - keyHeight * 0.7 {
                // After the last roll: continues the last row while it stays close and starts in the content area.
                guard let previous = rowLines.last, previous.midY - line.midY <= linePitch * tailGap, startsInContent(line, column: column, textStart: textStart, words: words, rightLimit: rightLimit) else { break }
            }
            rowLines.append(line)
        }
        guard !rowLines.isEmpty else { return nil }

        keys = repaired(keys, lines: rowLines, pitch: pitch, dieMaximum: dieMaximum)
        let rows = assign(rowLines, to: keys)
        let wrapWidth = rowLines.map { $0.rect.width }.max() ?? 0
        let tableRows = zip(keys, rows).map { key, lines in
            TablePdfDraft.Row(range: key.range, content: text(of: lines, wrapWidth: wrapWidth))
        }
        let bounds = rowLines.reduce(CGRect.null) { $0.union($1.rect) }
            .union(CGRect(x: column.minX, y: column.bottom, width: column.maxX - column.minX, height: column.top - column.bottom))
        return TablePdfDraft(
            page: page.number,
            title: head.title,
            header: head.header,
            die: head.die,
            rows: tableRows,
            bounds: bounds,
            keyColumn: column.minX...column.maxX,
            bodySize: bodySize
        )
    }

    /// The right edge of the cells the page draws from the roll column to the right: horizontal lines and boxes
    /// that touch each other, starting at the roll column, inside the rows of the column. `nil` when the page
    /// draws nothing there (a table without borders).
    static func drawnRightEdge(of column: Column, shapes: [CGRect]) -> CGFloat? {
        let slack: CGFloat = 2.5
        let rows = shapes.filter { shape in
            shape.height < 1 && shape.width > 3 && shape.midY <= column.top + 1 && shape.midY >= column.bottom - 1
        }
        // Start at the cell of the first roll.
        guard var edge = rows.filter({ $0.minX <= column.minX + slack && $0.maxX >= column.maxX - slack }).map(\.maxX).max() else { return nil }
        // In the order they start: the first one that starts beyond the edge ends the row. One pass, however many
        // pieces the lines are drawn in.
        for shape in rows.sorted(by: { $0.minX < $1.minX }) {
            guard shape.minX <= edge + slack else { break }
            if shape.maxX > edge + slack { edge = shape.maxX }
        }
        return edge > column.maxX + 4 ? edge : nil
    }

    /// Rolls the text layer lost are put back where the rows say they stand. A roll is missing when the numbers skip
    /// one (`5` then `7`) and a line of text stands where the row would be, or when the die gives more than the last
    /// roll and a line stands one row below it. Only a few rolls: a larger hole is a part of the table that was not read.
    static func repaired(_ keys: [Key], lines: [Line], pitch: CGFloat, dieMaximum: Int?) -> [Key] {
        guard keys.count >= 2, pitch > 0 else { return keys }
        let maximumMissing = 3
        func hasLine(near y: CGFloat) -> Bool { lines.contains { abs($0.midY - y) <= pitch * 0.4 } }
        func keyed(near y: CGFloat) -> Bool { keys.contains { abs($0.word.midY - y) <= pitch * 0.4 } }
        func synthetic(_ value: Int, like key: Key, at y: CGFloat) -> Key {
            var rect = key.word.rect
            rect.origin.y += y - key.word.midY
            return Key(range: value...value, word: TablePdfWord(text: "\(value)", rect: rect, size: key.word.size, isBold: key.word.isBold))
        }
        var result: [Key] = []
        for (index, key) in keys.enumerated() {
            result.append(key)
            guard index + 1 < keys.count else { continue }
            let next = keys[index + 1]
            let missing = next.range.lowerBound - key.range.upperBound - 1
            guard missing >= 1, missing <= maximumMissing else { continue }
            let step = (key.word.midY - next.word.midY) / CGFloat(missing + 1)
            guard abs(step - pitch) <= pitch * 0.35 else { continue }
            let positions = (1...missing).map { key.word.midY - step * CGFloat($0) }
            guard positions.allSatisfy({ hasLine(near: $0) && !keyed(near: $0) }) else { continue }
            for (offset, y) in positions.enumerated() { result.append(synthetic(key.range.upperBound + 1 + offset, like: key, at: y)) }
        }
        if let last = result.last, let dieMaximum, dieMaximum > last.range.upperBound, dieMaximum - last.range.upperBound <= maximumMissing {
            let missing = dieMaximum - last.range.upperBound
            let positions = (1...missing).map { last.word.midY - pitch * CGFloat($0) }
            if positions.allSatisfy({ hasLine(near: $0) && !keyed(near: $0) }) {
                for (offset, y) in positions.enumerated() { result.append(synthetic(last.range.upperBound + 1 + offset, like: last, at: y)) }
            }
        }
        return result
    }

    /// A line after the last roll belongs to the table only when it starts in the area of the
    /// results: a note under the table ("*: zerbricht nicht") starts at the table's edge.
    private static func startsInContent(_ line: Line, column: Column, textStart: CGFloat, words: [TablePdfWord], rightLimit: CGFloat) -> Bool {
        let height = line.height
        let onLine = words.filter { abs($0.midY - line.midY) <= height * 0.5 && $0.rect.maxX <= rightLimit && $0.rect.minX >= column.minX - 12 }
        let first = onLine.map(\.rect.minX).min() ?? line.minX
        return first >= textStart
    }

    /// The lines of `words`: words on one row, left to right, rows top to bottom.
    static func lines(of words: [TablePdfWord]) -> [Line] {
        var lines: [Line] = []
        for word in words.sorted(by: { $0.midY > $1.midY }) {
            if let last = lines.last, abs(last.midY - word.midY) <= min(last.height, word.rect.height) * 0.55 {
                lines[lines.count - 1].words.append(word)
            } else {
                lines.append(Line(words: [word], midY: word.midY))
            }
        }
        return lines.map { line in
            var sorted = line
            sorted.words.sort { $0.rect.minX < $1.rect.minX }
            sorted.midY = line.words.map(\.midY).reduce(0, +) / CGFloat(line.words.count)
            return sorted
        }
    }

    private static func medianPitch(of ys: [CGFloat]) -> CGFloat? {
        zip(ys, ys.dropFirst()).map { $0 - $1 }.filter { $0 > 0 }.upperMedian
    }

    // MARK: - Rows

    /// The lines of each row. A roll belongs to the line at its height (its anchor); the lines between two
    /// anchors are split at their widest gap (the padding between two rows), and a tie goes to the row above.
    /// The roll may stand at the top of its row, or in the middle of it.
    static func assign(_ lines: [Line], to keys: [Key]) -> [[Line]] {
        var rows = [[Line]](repeating: [], count: keys.count)
        guard !lines.isEmpty, !keys.isEmpty else { return rows }
        // The line at each roll's height. Keys are top to bottom, so the anchors never go back up.
        var anchors: [Int] = []
        for key in keys {
            let nearest = lines.indices.min { abs(lines[$0].midY - key.word.midY) < abs(lines[$1].midY - key.word.midY) } ?? 0
            anchors.append(max(nearest, anchors.last ?? 0))
        }
        for (row, anchor) in anchors.enumerated() where row == 0 || anchor != anchors[row - 1] { rows[row].append(lines[anchor]) }
        // Lines above the first anchor and below the last one.
        if anchors[0] > 0 { rows[0] = Array(lines[0..<anchors[0]]) + rows[0] }
        if let last = anchors.last, last + 1 < lines.count { rows[keys.count - 1] += lines[(last + 1)...] }
        for row in 0..<(keys.count - 1) {
            let first = anchors[row]
            let next = anchors[row + 1]
            guard next > first + 1 else { continue }
            // The gaps between the lines first...next: the widest one (the first on a tie) ends the row.
            var split = first
            var widest: CGFloat = -1
            for index in first..<next {
                let gap = lines[index].midY - lines[index + 1].midY
                if gap > widest + 0.5 { widest = gap; split = index }
            }
            if split > first { rows[row] += lines[(first + 1)...split] }
            if split + 1 < next { rows[row + 1] = Array(lines[(split + 1)..<next]) + rows[row + 1] }
        }
        return rows.map { $0.sorted { $0.midY > $1.midY } }
    }

    /// The text of the lines of a row. A line that ends where the others end wrapped, and goes on
    /// in the same sentence; a shorter line was ended on purpose and so starts a new line.
    static func text(of lines: [Line], wrapWidth: CGFloat) -> String {
        var result = ""
        var previous: Line?
        for line in lines {
            let text = lineText(line)
            guard !text.isEmpty else { continue }
            if let previous {
                let wrapped = previous.rect.width >= wrapWidth * 0.88
                if let joined = AdventureTextCleaner.joinedAtHyphen(result, text) {
                    result = joined
                } else {
                    result += (wrapped ? " " : "\n") + text
                }
            } else {
                result = text
            }
            previous = line
        }
        return result
    }

    /// The words of a line with a space between them; cells far apart get more room.
    private static func lineText(_ line: Line) -> String {
        line.words.map(\.text).joined(separator: " ")
    }

    // MARK: - Header

    /// The words of a line that stand together (no gap wider than a few spaces) and reach into `span`: a title is as wide
    /// as it is, also when it stands over several tables.
    private static func contiguous(_ words: [TablePdfWord], overlapping span: ClosedRange<CGFloat>) -> [TablePdfWord] {
        let sorted = words.sorted { $0.rect.minX < $1.rect.minX }
        var groups: [[TablePdfWord]] = []
        for word in sorted {
            if let last = groups.last?.last, word.rect.minX - last.rect.maxX <= max(word.rect.height, last.rect.height) * 1.5 {
                groups[groups.count - 1].append(word)
            } else {
                groups.append([word])
            }
        }
        return groups.first { group in
            (group.map(\.rect.maxX).max() ?? 0) > span.lowerBound && (group.map(\.rect.minX).min() ?? 0) < span.upperBound
        } ?? []
    }

    /// The text of a paragraph that goes on over the table ("können, wird mit einem W20 gewürfelt."), not a title: it
    /// starts in lower case, or ends like a sentence.
    static func isSentenceEnd(_ text: String) -> Bool {
        guard let first = text.first(where: \.isLetter), let last = text.last else { return false }
        return first.isLowercase || ".,;".contains(last)
    }

    /// The die, the header of the results and the title above the first roll, and the words they are made of.
    private static func header(above column: Column, words: [TablePdfWord], keyRects: Set<CGRect>, rightLimit: CGFloat, pitch: CGFloat) -> (die: String?, header: String?, title: String?, used: Set<CGRect>) {
        let none: (String?, String?, String?, Set<CGRect>) = (nil, nil, nil, [])
        let keyHeight = column.keys.map(\.word.rect.height).max() ?? 8
        let bodySize = column.keys.map(\.word.size).max() ?? keyHeight
        // The header stands over this table, not over a neighbour.
        let over = words.filter { !keyRects.contains($0.rect) && $0.rect.maxX > column.minX - 4 && $0.rect.minX < max(rightLimit, column.maxX) }
        // The rows over the first roll, nearest first. The nearest is the header when it has a die over the roll column.
        let rows = lines(of: over.filter { $0.midY > column.top && $0.midY < column.top + pitch * 8 }).sorted { $0.midY < $1.midY }
        guard let first = rows.first, first.midY - column.top <= pitch * 3.2 else { return none }
        guard let dieWord = first.words.first(where: { TablePdfRollKey.isDie($0.text) && $0.rect.maxX > column.minX - 4 && $0.rect.minX < column.maxX + 4 }) else { return none }
        // The header ends where the next table's die starts.
        let nextDie = first.words.first(where: { TablePdfRollKey.isDie($0.text) && $0.rect.minX > dieWord.rect.maxX })?.rect.minX ?? .infinity
        let headerWords = first.words.filter { $0.rect.minX > dieWord.rect.maxX - 0.5 && $0.rect.maxX <= nextDie && $0.rect.maxX <= rightLimit + 1 }
        var used = Set(headerWords.map(\.rect))
        used.insert(dieWord.rect)
        let headerRight = headerWords.map(\.rect.maxX).max() ?? column.maxX

        // The title: the next row up, set larger or in capitals, over the table, not the end of another table. It
        // may be wider than the table (it can stand over several).
        var title: String?
        let candidates = words.filter { !keyRects.contains($0.rect) && $0.midY > first.midY + first.height * 0.5 && $0.midY < first.midY + first.height * 3 }
        let span = column.minX - 2...max(headerRight, column.maxX) + 2
        for line in lines(of: candidates).sorted(by: { $0.midY < $1.midY }) {
            let band = contiguous(line.words, overlapping: span)
            guard !band.isEmpty else { continue }
            // Only the nearest row over the header can be its title.
            let isDisplay = band.contains { $0.size > bodySize * 1.1 }
            let startsWithKey = band.first.map { TablePdfRollKey.range(of: $0.text) != nil } ?? false
            let text = band.map(\.text).joined(separator: " ")
            if line.midY - first.midY <= first.height * 2.2, isDisplay, !startsWithKey, band.count <= 12, !isSentenceEnd(text) {
                title = text
                used.formUnion(band.map(\.rect))
            }
            break
        }
        let header = headerWords.map(\.text).joined(separator: " ")
        return (dieWord.text, header.isEmpty ? nil : header, title, used)
    }
}

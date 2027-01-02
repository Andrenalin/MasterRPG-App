// @copyright André Trettin

import CoreGraphics
import Foundation

/// A page for the entry finder: its words, and the places that tables already took (a dice table, a ruled grid).
struct TablePdfEntryPage: Sendable, Equatable {
    var words: TablePdfPageWords
    var taken: [CGRect]
}

/// Finds lists of named entries in the running text: talents, spells, potions, magic items. Each entry starts with
/// its name (a heading set larger than the text, a bold line, or a bold word at the start of a line) and goes on
/// until the next entry. The entries of one list follow each other, over columns and pages, under one title.
///
/// Reading order and columns come from `AdventureReadingOrder`, the same cut the Adventure text uses.
enum TablePdfEntryFinder {
    static func drafts(on pages: [TablePdfEntryPage]) -> [TablePdfListDraft] {
        let body = bodySize(of: pages)
        guard body > 0 else { return [] }
        var fragments: [Fragment] = []
        var part = 0
        for page in pages {
            let (found, parts) = fragmentsOf(page, body: body, firstPart: part)
            fragments += found
            part += parts
        }
        let markNames = markNames(of: pages)
        return lists(from: sections(from: withoutLabels(fragments), body: body), body: body, markNames: markNames)
    }

    /// The names of the circle colours, in the language of the pages; English where no page has a mark.
    private static func markNames(of pages: [TablePdfEntryPage]) -> [TablePdfMark.Shade: String] {
        guard pages.contains(where: { !$0.words.marks.isEmpty }) else { return TablePdfMark.englishNames }
        let words = pages.lazy.flatMap(\.words.words).prefix(2000).map(\.text)
        return TablePdfMark.names(forText: words.joined(separator: " "))
    }

    /// A bold word that starts lines all over the book ("Preis:", "Beispiel:") labels a value; it names no entry.
    private static func withoutLabels(_ fragments: [Fragment]) -> [Fragment] {
        var counts: [String: Int] = [:]
        for fragment in fragments {
            if case let .leadIn(name, _) = fragment.role { counts[name.lowercased(), default: 0] += 1 }
        }
        return fragments.map { fragment in
            guard case let .leadIn(name, _) = fragment.role, counts[name.lowercased(), default: 0] >= labelCount else { return fragment }
            var result = fragment
            result.role = .body
            return result
        }
    }

    // MARK: Fragments

    private enum Role: Equatable {
        case heading
        /// A bold word or words at the start of a line of text; the rest of the line is the text.
        case leadIn(name: String, rest: String)
        /// A line of bold words by itself, above the text of its entry.
        case boldLine
        case body
    }

    private struct Fragment {
        var line: TablePdfLine
        var role: Role
        var page: Int
        /// Which column (part of the page) the fragment is in.
        var part: Int
        /// The circled numbers beside a heading.
        var marks: [TablePdfMark] = []
    }

    /// The marks in a row right of `line`: the first one close behind it, each next one close behind the one before.
    private static func marks(beside line: TablePdfLine, of marks: [TablePdfMark]) -> [TablePdfMark] {
        var end = line.rect.maxX
        var found: [TablePdfMark] = []
        for mark in marks.sorted(by: { $0.rect.minX < $1.rect.minX }) {
            guard mark.rect.midY > line.rect.minY, mark.rect.midY < line.rect.maxY, mark.rect.minX > line.rect.minX else { continue }
            guard mark.rect.minX - end < line.size * (found.isEmpty ? 4 : 1.5) else { break }
            found.append(mark)
            end = mark.rect.maxX
        }
        return found
    }

    /// The size of the body text: the size most letters are set in.
    static func bodySize(of pages: [TablePdfEntryPage]) -> CGFloat {
        var counts: [Int: Int] = [:]
        for page in pages {
            for word in page.words.words where word.size >= 6 && word.size <= 20 {
                counts[Int((word.size * 2).rounded()), default: 0] += word.text.count
            }
        }
        // A tie goes to the smaller size, not to whatever the dictionary gives first.
        guard let best = counts.max(by: { ($0.value, -$0.key) < ($1.value, -$1.key) }) else { return 0 }
        return CGFloat(best.key) / 2
    }

    private static func fragmentsOf(_ page: TablePdfEntryPage, body: CGFloat, firstPart: Int) -> ([Fragment], Int) {
        let size = page.words.size
        let words = page.words.words.filter { word in
            // The running header, the page number and the tabs at the edge are no text of a list.
            word.size <= body * maximumWordFactor && word.midY < size.height * (1 - topMargin) && word.midY > size.height * bottomMargin && word.midX < size.width * (1 - rightMargin)
                && !page.taken.contains { $0.contains(CGPoint(x: word.midX, y: word.midY)) }
        }
        let lines = TablePdfLine.fragments(of: words)
        guard !lines.isEmpty else { return ([], 0) }
        let items = lines.enumerated().map { AdventureReadingOrder.Item(id: $0.offset, rect: $0.element.rect) }
        let parts = AdventureReadingOrder.parts(of: items, lineHeight: body * 1.2)
        var result: [Fragment] = []
        for (index, items) in parts.enumerated() {
            let ordered = items.map { lines[$0.id] }
            for (position, line) in ordered.enumerated() {
                let next = position + 1 < ordered.count ? ordered[position + 1] : nil
                var fragment = Fragment(line: line, role: role(of: line, next: next, body: body), page: page.words.number, part: firstPart + index)
                if fragment.role == .heading { fragment.marks = marks(beside: line, of: page.words.marks) }
                result.append(fragment)
            }
        }
        return (result, parts.count)
    }

    private static func role(of line: TablePdfLine, next: TablePdfLine?, body: CGFloat) -> Role {
        if line.size >= body * headingFactor { return .heading }
        guard line.size <= body * 1.3, line.words.first?.isBold == true else { return .body }
        if line.isBold {
            // A bold line alone that the text follows names an entry. Bold text that runs on is only emphasised.
            let isShort = line.words.count <= maximumNameWords && line.text.count <= maximumNameLength
            return isShort && next?.isBold == false && next.map({ $0.size <= body * 1.3 }) == true ? .boldLine : .body
        }
        let bold = line.words.prefix { $0.isBold }
        let name = bold.map(\.text).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " :–-"))
        guard bold.count <= maximumNameWords, name.count <= maximumNameLength, name.contains(where: \.isLetter) else { return .body }
        let rest = line.words.dropFirst(bold.count).map(\.text).joined(separator: " ")
        return .leadIn(name: name, rest: rest)
    }

    // MARK: Sections

    private enum Kind: Equatable {
        case heading(size: Int)
        case leadIn
        case boldLine

        var isHeading: Bool { if case .heading = self { true } else { false } }
    }

    private struct Section {
        var name: String
        var kind: Kind
        var size: CGFloat
        var page: Int
        var part: Int
        var lines: [TablePdfLine] = []
        var rest = ""
        var minY: CGFloat
        var marks: [TablePdfMark] = []
    }

    /// The entries and titles of the text, in order. A heading starts a section; a bold line or a bold lead-in
    /// starts one only right below a title or in a run of its own kind, so that emphasis inside a text does not.
    private static func sections(from fragments: [Fragment], body: CGFloat) -> [Section] {
        var sections: [Section] = []
        for fragment in fragments {
            let line = fragment.line
            switch fragment.role {
            case .heading:
                if var last = sections.last, last.kind.isHeading, last.lines.isEmpty, last.rest.isEmpty,
                   last.part == fragment.part, abs(last.size - line.size) < 0.6, last.minY - line.rect.maxY < line.size * maximumHeadingGap {
                    last.name += " " + line.text
                    last.minY = line.rect.minY
                    last.marks += fragment.marks
                    sections[sections.count - 1] = last
                } else {
                    sections.append(Section(name: line.text, kind: .heading(size: Int(line.size.rounded())), size: line.size, page: fragment.page, part: fragment.part, minY: line.rect.minY, marks: fragment.marks))
                }
            case let .leadIn(name, rest):
                if startsRun(of: .leadIn, in: sections) {
                    sections.append(Section(name: name, kind: .leadIn, size: line.size, page: fragment.page, part: fragment.part, rest: rest, minY: line.rect.minY))
                } else {
                    append(line, to: &sections)
                }
            case .boldLine:
                if startsRun(of: .boldLine, in: sections) {
                    sections.append(Section(name: line.text, kind: .boldLine, size: line.size, page: fragment.page, part: fragment.part, minY: line.rect.minY))
                } else {
                    append(line, to: &sections)
                }
            case .body:
                append(line, to: &sections)
            }
        }
        return sections
    }

    private static func append(_ line: TablePdfLine, to sections: inout [Section]) {
        guard !sections.isEmpty else { return }
        sections[sections.count - 1].lines.append(line)
        sections[sections.count - 1].minY = line.rect.minY
    }

    /// An entry of `kind` can start here: the section before is a title (a heading with no text of its own) or
    /// an entry of the same kind.
    private static func startsRun(of kind: Kind, in sections: [Section]) -> Bool {
        guard let last = sections.last else { return false }
        if last.kind == kind { return true }
        return last.kind.isHeading && last.lines.isEmpty && last.rest.isEmpty
    }

    // MARK: Lists

    private struct Run {
        var kind: Kind
        var title: String
        var sections: [Section]

        var lastPage: Int { sections.last?.page ?? 0 }
    }

    private static func lists(from sections: [Section], body: CGFloat, markNames: [TablePdfMark.Shade: String]) -> [TablePdfListDraft] {
        // A heading with no text of its own is a title. The titles in force are those larger than what follows.
        var titles: [(size: CGFloat, text: String, page: Int)] = []
        var runTitle = (text: "", page: 0)
        var runs: [Run] = []
        for section in sections {
            let isTitle = section.kind.isHeading && section.lines.isEmpty && section.rest.isEmpty
            if isTitle {
                titles.removeAll { $0.size <= section.size }
                titles.append((section.size, section.name, section.page))
                runTitle = (section.name, section.page)
                runs.append(Run(kind: .boldLine, title: "", sections: []))
                continue
            }
            let title: String
            switch section.kind {
            case .heading:
                title = titles.last { $0.size > section.size && section.page - $0.page <= maximumTitleDistance }?.text ?? ""
            case .leadIn, .boldLine:
                title = section.page - runTitle.page <= maximumTitleDistance ? runTitle.text : ""
            }
            if let last = runs.last, last.kind == section.kind, last.title == title, !last.sections.isEmpty {
                runs[runs.count - 1].sections.append(section)
            } else {
                runs.append(Run(kind: section.kind, title: title, sections: [section]))
            }
        }
        return merged(runs.filter { !$0.sections.isEmpty }).compactMap { draft(from: $0, markNames: markNames) }
    }

    /// A catalogue of entries (talents, spells) may be interrupted by a page of another layout. Runs of one kind
    /// that are a page or two apart, with the names going on in alphabetical order, are one list.
    private static func merged(_ runs: [Run]) -> [Run] {
        var result: [Run] = []
        for run in runs {
            // The run it goes on: the latest of its kind, a few runs back (the page of another layout stands between).
            if let index = result.indices.reversed().prefix(lookBack).first(where: { result[$0].kind == run.kind }), run.kind.isHeading,
               run.sections[0].page - result[index].lastPage <= maximumPageGap,
               result[index].title == run.title || isAlphabetical(result[index].sections, then: run.sections) {
                result[index].sections += run.sections
            } else {
                result.append(run)
            }
        }
        return result
    }

    private static func isCatalogue(_ entries: [Section]) -> Bool {
        let names = entries.map(\.name)
        let pairs = zip(names, names.dropFirst())
        let ascending = pairs.filter { $0.localizedStandardCompare($1) != .orderedDescending }.count
        if ascending * 100 >= max(1, names.count - 1) * ascendingShare { return true }
        if names.filter({ $0.hasSuffix(":") }).count * 10 >= names.count * 7 { return true }
        return sharesNotation(entries.map { text(of: $0) })
    }

    /// Most texts repeat one bracketed notation ("[Set]", "(III/1LP)"): entries of one kind, in whatever order the book
    /// has them (the talents of each culture, grouped by people).
    static func sharesNotation(_ texts: [String]) -> Bool {
        var textsWith: [String: Int] = [:]
        for text in texts {
            var counts: [String: Int] = [:]
            for match in text.matches(of: #/[\(\[][^\(\)\[\]]{1,14}[\)\]]/#) {
                // The numbers, Arabic or Roman, are what differs from item to item.
                let notation = String(match.output).replacing(#/\d+|\b[IVX]+\b/#, with: "#")
                counts[notation, default: 0] += 1
            }
            for (notation, count) in counts where count >= 2 { textsWith[notation, default: 0] += 1 }
        }
        return textsWith.values.contains { $0 * 10 >= texts.count * 7 }
    }

    /// The second run starts where the first stopped: with the same letter or a later one.
    private static func isAlphabetical(_ first: [Section], then second: [Section]) -> Bool {
        guard first.count >= minimumEntries / 2, let last = first.last?.name.first, let next = second.first?.name.first else { return false }
        return String(last).localizedStandardCompare(String(next)) != .orderedDescending
    }

    private static func draft(from run: Run, markNames: [TablePdfMark.Shade: String]) -> TablePdfListDraft? {
        // A heading that is no name (a box of prices on the last page) is not an entry.
        let entries = run.sections.filter { $0.name.split(separator: " ").count <= maximumNameWords + 1 }
        guard entries.count >= minimumEntries, let first = entries.first else { return nil }
        let isHeading = run.kind.isHeading
        let list = entries.map { entry in
            let marks = TablePdfMark.line(of: entry.marks, names: markNames)
            let content = [marks, text(of: entry)].filter { !$0.isEmpty }.joined(separator: "\n")
            return PdfListEntry(name: isHeading ? TablePdfNaming.cased(entry.name, abbreviationLength: 2) : entry.name, content: content)
        }
        // Headings of a catalogue go in alphabetical order (talents, spells) or define terms ("Stärke (ST):"); the
        // sections of a chapter go in the order of the subject.
        if isHeading, !isCatalogue(entries) { return nil }
        // Entry names are short and differ; a run of "Beispiel:" or of paragraphs is no list.
        let names = list.map { $0.name.lowercased() }
        guard Set(names).count * 10 >= names.count * 8 else { return nil }
        guard list.filter({ !$0.content.isEmpty }).count * 10 >= list.count * 7 else { return nil }
        let height = entries.map(\.minY).min() ?? 0
        return TablePdfListDraft(page: first.page, title: run.title, entries: list, note: "", bounds: CGRect(x: 0, y: height, width: 0, height: 0))
    }

    /// The text of an entry: the lines joined by spaces (a word broken at the end of a line is mended), a paragraph
    /// on a line of its own.
    private static func text(of section: Section) -> String {
        var result = section.rest
        var previous: TablePdfLine?
        for line in section.lines {
            let text = line.text
            if result.isEmpty {
                result = text
            } else if let previous, previous.rect.minY - line.rect.maxY > line.size * paragraphGap || abs(previous.size - line.size) > 0.5 {
                result += "\n" + text
            } else if let joined = AdventureTextCleaner.joinedAtHyphen(result, text) {
                result = joined
            } else {
                result += " " + text
            }
            previous = line
        }
        return result
    }

    /// A word set larger than this many times the body text is a decoration (a chapter title drawn over the page).
    private static let maximumWordFactor: CGFloat = 3.2
    /// Type this many times larger than the body text is a heading.
    private static let headingFactor: CGFloat = 1.5
    /// The page's top, bottom and right edge hold running headers, page numbers and tabs.
    private static let topMargin: CGFloat = 0.07
    private static let bottomMargin: CGFloat = 0.07
    private static let rightMargin: CGFloat = 0.07
    private static let maximumNameWords = 5
    private static let maximumNameLength = 45
    /// A bold lead-in that starts this many lines of the book is a label.
    private static let labelCount = 4
    /// A title names the entries on the pages after it, this many at most.
    private static let maximumTitleDistance = 3
    /// The lines of one heading that wraps stand closer than this many sizes of its type; a title and the name of the
    /// first entry below it stand apart.
    private static let maximumHeadingGap: CGFloat = 0.5
    /// A catalogue has this percentage of its names in ascending order.
    private static let ascendingShare = 85
    /// A run goes on a run of its kind at most this many runs back.
    private static let lookBack = 4
    /// Runs this many pages apart can be one list.
    private static let maximumPageGap = 2
    /// A list has at least this many entries.
    private static let minimumEntries = 6
    /// A gap of this many sizes between two lines starts a paragraph.
    private static let paragraphGap: CGFloat = 0.45
}

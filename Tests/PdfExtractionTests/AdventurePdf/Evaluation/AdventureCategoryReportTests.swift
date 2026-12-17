// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import PDFKit
import Testing

@testable import GeneratorRPG

/// Runs the whole Adventure from PDF reading on every fixture and prints what each category got: the share of the text
/// and the items with their pages. Opt-in (`TEST_RUNNER_CATEGORY_REPORT=1`), minutes long, prints only.
@Suite("Category report of the fixtures", .serialized, .enabled(if: ProcessInfo.processInfo.environment["CATEGORY_REPORT"] == "1"))
struct AdventureCategoryReportTests {
    struct Case: Sendable, CustomTestStringConvertible {
        var name: String
        var pdfIndex = 0
        var testDescription: String { name }
    }

    static let cases = [
        Case(name: "Der Turm des Sturmrufer"),
        Case(name: "Der verlassen Magierturm"),
        Case(name: "Angriff au f das Wurzelnest", pdfIndex: 1),
        Case(name: "Asche der Drachen"),
        Case(name: "Die Schrecken der Drachenfeste"),
        Case(name: "Schrecken des Sternenmeers"),
        Case(name: "Halle von Barcamar", pdfIndex: 1)
    ]

    @Test("Report", arguments: cases)
    func report(_ testCase: Case) async throws {
        if let only = ProcessInfo.processInfo.environment["CATEGORY_ONLY"], !only.split(separator: ",").contains(where: { testCase.name.hasPrefix($0) }) { return }
        let fixture = try AdventureGmzFixture.load(named: testCase.name)
        let document = try fixture.document(at: testCase.pdfIndex)
        let pageCount = document.pageCount
        let text = try await AdventureFixtureReads.shared.text(named: testCase.name, pdfIndex: testCase.pdfIndex)
        let classification = text.classified()
        let found = try await AdventurePdfPictures.read(document, text: text, classification: classification)
        let pictures = try await AdventurePdfPictures.refined(found, text: text, classification: classification)
        let named = AdventurePdfPictures.named(pictures, pdfName: testCase.name)
        let maps = AdventureMapReader.maps(in: text, classification: classification, pictures: named)
        let isDump = ProcessInfo.processInfo.environment["CATEGORY_DUMP"] == "1"
        // CATEGORY_LINES=<page>: what Vision read on that page that the text layer lacks, and whether each line is a title.
        if let number = ProcessInfo.processInfo.environment["CATEGORY_LINES"].flatMap({ Int($0) }), let pdfPage = document.page(at: number - 1) {
            let layout = AdventurePdfPageReader.layout(of: pdfPage, number: number)
            if let result = try await AdventureImageText.read(page: pdfPage, layout: layout) {
                let body = AdventureImageText.bodyHeight(of: [result]) ?? 0
                print("LINES \(testCase.name) | page \(number) body height \(body) regions \(AdventureImageText.regions(of: layout).map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" })")
                for line in result.uncovered {
                    let verdict = AdventureImageText.isTitle(line, bodyHeight: body, pageSize: layout.size)
                    print("LINES \(testCase.name) | \(Int(line.bounds.minX)),\(Int(line.bounds.minY)) \(Int(line.bounds.width))x\(Int(line.bounds.height)) conf \(line.confidence) title \(verdict) '\(line.text.prefix(60))'")
                }
            }
        }
        print("REPORT-RUNNING \(testCase.name) | \(text.report.removedRunningLines)")
        // CATEGORY_PAGE=<page>: the blocks of the text on that page, in order (what the reader made of it).
        if let number = ProcessInfo.processInfo.environment["CATEGORY_PAGE"].flatMap({ Int($0) }) {
            for section in text.sections {
                for region in section.regions where region.page == number {
                    print("PAGE \(testCase.name) | \(region.isTitle ? "#" : "-") \(Int(region.bounds.minX)),\(Int(region.bounds.minY)) \(Int(region.bounds.width))x\(Int(region.bounds.height)) '\(region.text)'")
                }
            }
        }
        let tables = isDump ? PdfExtractedTables() : try await TablePdfImport.readAll(document, pageNumbers: Set(1...max(1, pageCount)), adventureText: text)

        // Share of the letters of the text by what the labelling says.
        var letters: [AdventureTextKind: Int] = [:]
        for segment in classification.segments {
            letters[segment.kind, default: 0] += segment.text.filter(\.isLetter).count
        }
        let total = max(1, letters.values.reduce(0, +))
        func share(_ kind: AdventureTextKind) -> String { String(format: "%.0f%%", Double(letters[kind] ?? 0) * 100 / Double(total)) }
        let name = testCase.name
        print("REPORT \(name) | pages \(pageCount) | letters \(total) | text share adventure \(share(.adventure)) map \(share(.map)) character \(share(.character)) table \(share(.table))")

        func page(of segment: AdventureTextSegment) -> Int {
            text.sections.indices.contains(segment.sectionRange.lowerBound) ? text.sections[segment.sectionRange.lowerBound].firstPage : 0
        }
        for segment in classification.segments(of: .character) {
            print("REPORT-CHARACTER \(name) | p\(page(of: segment)) \(segment.name ?? "-") (\(segment.text.count) chars)")
        }
        for segment in classification.segments(of: .table) {
            print("REPORT-TABLETEXT \(name) | p\(page(of: segment)) \(segment.name ?? "-") (\(segment.text.count) chars)")
        }
        for map in maps {
            print("REPORT-MAP \(name) | p\(map.page) '\(map.name)' rooms \(map.rooms.count) picture \(map.picture.pixelWidth)x\(map.picture.pixelHeight)")
        }
        for table in tables.dice { print("REPORT-DICE \(name) | p\(table.page) '\(table.name)' die \(table.die ?? "-") rows \(table.rows.count)") }
        for list in tables.lists { print("REPORT-LIST \(name) | p\(list.page) '\(list.name)' entries \(list.entries.count)") }
        for (index, picture) in named.enumerated() {
            let use: String = switch picture.use {
            case .adventure: "photo"
            case .character: "portrait"
            case .map: "map"
            }
            print("REPORT-PICTURE \(name) | #\(index) p\(picture.page) \(use) \(picture.pixelWidth)x\(picture.pixelHeight) '\(picture.name)'")
        }
        print("REPORT-SECTIONS \(name) | \(text.sections.count): " + text.sections.map { "p\($0.firstPage) \($0.title.prefix(30))" }.joined(separator: " ; "))
        // The names the import gives its items: written like names, with no capital left inside a word. Prints what changed
        // and what is still mixed up after `AdventureTitleCase.normalized`.
        var names: [(kind: String, page: Int, name: String)] = text.sections.map { ("entry", $0.firstPage, $0.title) }
        names += named.map { ("picture", $0.page, $0.name) }
        names += maps.map { ("map", $0.page, $0.name) }
        names += tables.dice.map { ("dice", $0.page, $0.name) }
        names += tables.lists.map { ("list", $0.page, $0.name) }
        names += AdventureStatBlockReader.characters(in: text, classification: classification).compactMap { creature in
            creature.name.map { ("character", creature.page, $0) }
        }
        var changed = 0
        var remaining = 0
        for (kind, page, original) in names where !original.isEmpty {
            let written = AdventureTitleCase.normalized(original)
            let inner = AdventureTitleCase.wordsWithInnerCapitals(in: written)
            if written != original { changed += 1 }
            if !inner.isEmpty { remaining += 1 }
            if written != original || !inner.isEmpty {
                print("REPORT-CASE \(name) | \(kind) p\(page) '\(original)' -> '\(written)'\(inner.isEmpty ? "" : " STILL \(inner)")")
            }
        }
        print("REPORT-CASE-SUMMARY \(name) | names \(names.count) changed \(changed) still mixed \(remaining)")
        if ProcessInfo.processInfo.environment["CATEGORY_DUMP"] == "1" {
            for (index, picture) in named.enumerated() {
                print("DUMP-PICTURE \(name) | #\(index) p\(picture.page) bounds \(picture.bounds.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" } ?? "-") use \(picture.use) level \(picture.levelName ?? "-") caption \(picture.caption ?? "-") section \(picture.sectionIndex.map(String.init) ?? "-")")
            }
            for (index, section) in text.sections.enumerated() {
                for region in section.regions where region.isTitle {
                    print("DUMP-TITLE \(name) | s\(index) p\(region.page) \(Int(region.bounds.minX)),\(Int(region.bounds.minY)) \(Int(region.bounds.width))x\(Int(region.bounds.height)) '\(region.text)'")
                }
            }
            for (index, section) in text.sections.enumerated() {
                for region in section.regions where !region.isTitle && region.text.localizedStandardContains("erste etage") {
                    print("DUMP-ETAGE \(name) | s\(index) p\(region.page) \(Int(region.bounds.minX)),\(Int(region.bounds.minY)) \(Int(region.bounds.width))x\(Int(region.bounds.height)) '\(region.text.prefix(120))'")
                }
            }
            for (index, picture) in named.enumerated() {
                guard case .map = picture.use, let rect = picture.bounds else { continue }
                let shown = Set(text.labels.filter { $0.page == picture.page && rect.contains(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY)) }.compactMap { AdventurePictureAssignment.key(of: $0.text) })
                for (groupIndex, group) in classification.maps.enumerated() {
                    let keys = Set(AdventureMapReader.rooms(of: group, in: text).rooms.compactMap { AdventurePictureAssignment.key(of: $0.name) })
                    print("DUMP-SHARED \(name) | picture #\(index) p\(picture.page) group \(groupIndex) shared \(keys.intersection(shown).sorted()) of keys \(keys.sorted())")
                }
            }
            for label in text.labels { print("DUMP-LABEL \(name) | p\(label.page) \(Int(label.bounds.minX)),\(Int(label.bounds.minY)) \(Int(label.bounds.width))x\(Int(label.bounds.height)) '\(label.text)'") }
            for (index, group) in classification.maps.enumerated() {
                print("DUMP-GROUP \(name) | #\(index) '\(group.name ?? "-")' sections \(group.sectionIndices)")
            }
        }
    }
}

#endif

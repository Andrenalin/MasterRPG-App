// @copyright André Trettin

#if !os(tvOS)

import Foundation
import PDFKit
import RPGResourcesDebug
import Testing

@testable import GeneratorRPG

/// The adventures of the `AbenteuerPDFextractor` fixtures: their titles are pictures (Der verlassene
/// Magierturm) or outlines (Der Turm des Sturmrufers), so the text layer has none of them.
@Suite("Adventure PDF titles of the fixtures")
struct AdventureImageTextFixtureTests {
    /// The PDF inside an export: the app's own framed file keeps it as it is.
    static func document(named name: String) throws -> PDFDocument {
        let url = try #require(ResourcesDebug.adventurePdfFixtureUrl(named: name), "fixture \(name) is not in the bundle")
        let data = try Data(contentsOf: url)
        let start = try #require(data.range(of: Data("%PDF-".utf8)), "no PDF in \(name)")
        let end = try #require(data.range(of: Data("%%EOF".utf8), options: .backwards), "PDF of \(name) has no end")
        let document = PDFDocument(data: data.subdata(in: start.lowerBound..<end.upperBound))
        return try #require(document, "PDF of \(name) cannot be opened")
    }

    private func titles(of name: String, readsImageText: Bool) async throws -> AdventureText {
        let document = try Self.document(named: name)
        return try await AdventurePdfText.read(PdfPageTextReader.ReadOnlyDocument(document: document), readsImageText: readsImageText)
    }

    /// What Vision reads differs a little between systems and versions ("ABERTEUERBEGINN",
    /// "ZWEITER STOGK"): a title is found when the start of one of the parts of a section title
    /// is at most two letters away from it.
    static func isFound(_ expected: String, in titles: [String]) -> Bool {
        titles.contains { title in
            title.components(separatedBy: " – ").contains { part in
                editDistance(Array(expected), Array(part.prefix(expected.count))) <= 2
            }
        }
    }

    static func editDistance(_ a: [Character], _ b: [Character]) -> Int {
        var previous = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var row = [i + 1]
            for (j, y) in b.enumerated() {
                row.append(min(previous[j + 1] + 1, row[j] + 1, previous[j] + (x == y ? 0 : 1)))
            }
            previous = row
        }
        return previous[b.count]
    }

    @Test("Titles that are pictures are read and most of the pictures are resolved")
    func pictureTitles() async throws {
        let without = try await titles(of: "Der verlassen Magierturm", readsImageText: false)
        #expect(without.report.pictureTitleCount > 0)
        #expect(without.sections.allSatisfy { $0.title.isEmpty })

        let text = try await titles(of: "Der verlassen Magierturm", readsImageText: true)
        let found = text.sections.map(\.title)

        #expect(text.report.imageTitleCount >= 8)
        // A title Vision misses stays a picture title (one of ten does on the simulator).
        #expect(text.report.pictureTitleCount <= without.report.pictureTitleCount / 3)
        #expect(text.report.isUsable)
        let expected = ["ERSTER STOCK", "ZWEITER STOCK", "DRITTER STOCK", "VIERTER STOCK", "FÜNFTER STOCK"]
        let missing = expected.filter { !Self.isFound($0, in: found) }
        #expect(missing.count <= 1, "missing \(missing) in \(found)")
    }

    @Test("Titles that are outlines are read")
    func outlineTitles() async throws {
        let without = try await titles(of: "Der Turm des Sturmrufer", readsImageText: false)
        #expect(without.sections.allSatisfy { $0.title.isEmpty })

        let text = try await titles(of: "Der Turm des Sturmrufer", readsImageText: true)
        let found = text.sections.map(\.title)

        #expect(text.report.imageTitleCount >= 8)
        #expect(text.report.isUsable)
        let expected = ["HINTERGRUND", "ABENTEUERBEGINN", "ERDGESCHOSS", "KELLER", "DER ENDKAMPF", "DER ABRISS"]
        let missing = expected.filter { !Self.isFound($0, in: found) }
        #expect(missing.count <= 1, "missing \(missing) in \(found)")
    }

    @Test("Text that is outlines, not only the titles, is read: the stat blocks")
    func outlineBodyText() async throws {
        let without = try await titles(of: "Der Turm des Sturmrufer", readsImageText: false)
        let text = try await titles(of: "Der Turm des Sturmrufer", readsImageText: true)
        let content = text.sections.map(\.content).joined(separator: "\n")

        #expect(text.report.imageTextLineCount >= 30)
        #expect(content.count > without.sections.map(\.content).joined().count + 500)
        #expect(text.report.isUsable)
        // Words of the stat blocks; Vision reads some of them wrong, so a few are enough.
        let words = ["Bewaffnung", "Panzerung", "Luftstoß", "Keine feste Gestalt", "doppelten Schaden", "Dunkelsicht"]
        let found = words.filter { content.localizedStandardContains($0) }
        #expect(found.count >= 3, "found only \(found)")
    }

    @Test("The fuzzy comparison finds a title with a letter wrong or a part cut off, and not another title")
    func fuzzy() {
        #expect(Self.isFound("ABENTEUERBEGINN", in: ["ABERTEUERBEGINN"]))
        #expect(Self.isFound("ERSTER STOCK", in: ["ERSTER STOCK - GASTEC"]))
        #expect(Self.isFound("DER ENDKAMPF", in: ["KELLER – DER ENDKAMPF"]))
        #expect(!Self.isFound("KELLER", in: ["DACH", "HINTERGRUND"]))
    }
}

#endif

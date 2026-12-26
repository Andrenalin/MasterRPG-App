// @copyright André Trettin

#if !os(tvOS) && canImport(Testing)
import CoreGraphics
import CoreRPG
import CoreText
import Foundation
import GeneratorRPG
import Testing

@testable import PdfRPG

/// What "New Rule / Character / Table from PDF" get from the PDF module, on small PDFs made by the test.
@Suite("PDF import entry points", .serialized)
@MainActor
struct PdfImportEntryPointTests {
    private struct Line {
        let text: String
        let x: CGFloat
        let y: CGFloat
        var size: CGFloat = 11
    }

    private static func pdf(_ pages: [[Line]], password: String? = nil) throws -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let options = password.map {
            [kCGPDFContextUserPassword as String: $0, kCGPDFContextOwnerPassword as String: $0] as CFDictionary
        }
        let consumer = try #require(CGDataConsumer(data: data))
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, options))
        for lines in pages {
            context.beginPDFPage(nil)
            for line in lines {
                let attributes = [kCTFontAttributeName: CTFontCreateWithName("Helvetica" as CFString, line.size, nil)] as CFDictionary
                let string = try #require(CFAttributedStringCreate(nil, line.text as CFString, attributes))
                context.textPosition = CGPoint(x: line.x, y: line.y)
                CTLineDraw(CTLineCreateWithAttributedString(string), context)
            }
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    /// A library PDF item with `data` as its file.
    private func item(_ data: Data, name: String, in root: PdfRootModel) async throws -> UUID {
        let id = await root.itemControllable.addNew(type: .entry)
        root.editControllable.reset(name: name, description: nil, tags: nil, itemId: id, forceSave: true)
        try await root.editControllable.resetFile(data: data, itemId: id, path: "", forceSave: true)
        return id
    }

    private static let treasureRows = ["Gold coins", "Silver ring", "Old map", "Rusty key", "Red potion", "Nothing at all"]

    private static var treasurePage: [Line] {
        [Line(text: "Treasure", x: 72, y: 780, size: 16), Line(text: "1d6", x: 72, y: 750), Line(text: "Result", x: 140, y: 750)]
            + treasureRows.enumerated().flatMap { index, row in
                let y = 730 - CGFloat(index) * 18
                return [Line(text: "\(index + 1)", x: 72, y: y), Line(text: row, x: 140, y: y)]
            }
    }

    @Test("A dice table is read, from the whole PDF and from the asked pages only")
    func tableContent() async throws {
        let root = PdfRootModel.testRoot()
        let intro = [Line(text: "This page tells a story and holds no table at all.", x: 72, y: 780)]
        let id = try await item(try Self.pdf([intro, Self.treasurePage]), name: "Loot book", in: root)

        let content = try await root.tableContent(for: id)

        #expect(content.name == "Loot book")
        let table = try #require(content.tables.first)
        #expect(content.tables.count == 1)
        #expect(table.rows.count == Self.treasureRows.count)

        #expect(try await root.tableContent(for: id, pageNumbers: [1]).tables.isEmpty)
        #expect(try await root.tableContent(for: id, pageNumbers: [2]).tables.count == 1)
    }

    @Test("A character sheet gives its label and value pairs")
    func sourceContent() async throws {
        let root = PdfRootModel.testRoot()
        // A page with less than 40 characters of text is read as a scan, so the sheet has a title.
        let sheet = [
            Line(text: "Character sheet for adventurers and heroes", x: 72, y: 790, size: 14),
            Line(text: "Strength:", x: 72, y: 700), Line(text: "14", x: 200, y: 700),
            Line(text: "Dexterity:", x: 72, y: 670), Line(text: "9", x: 200, y: 670)
        ]
        let id = try await item(try Self.pdf([sheet]), name: "Sheet", in: root)

        let content = try await root.sourceContent(for: id)

        #expect(content.name == "Sheet")
        #expect(content.portraitImageData == nil)
        #expect(content.pairs.contains { $0.label == "Strength" && $0.value == "14" })
        #expect(content.pairs.contains { $0.label == "Dexterity" && $0.value == "9" })
    }

    @Test("A rulebook gives its text, its tables and its chapters on character creation")
    func ruleContent() async throws {
        let root = PdfRootModel.testRoot()
        let creation = [
            Line(text: "Character Creation", x: 72, y: 780, size: 20),
            Line(text: "Choose a people and a class for your character.", x: 72, y: 750),
            Line(text: "Then roll six dice for your attributes.", x: 72, y: 732)
        ]
        let id = try await item(try Self.pdf([creation, Self.treasurePage]), name: "Rules", in: root)

        let content = try await root.ruleContent(for: id, readsPortraits: false)

        #expect(content.name == "Rules")
        #expect(content.language.id == "en")
        #expect(content.chapters.flatMap(\.paragraphs).contains { $0.text.contains("Choose a people") })
        #expect(content.tables.tables.count == 1)
        #expect(content.chapters.contains { $0.kind == .creation })
        #expect(content.creatures.creatures.isEmpty)
    }

    @Test("A file that is no PDF, and one behind a password, are refused with their reason")
    func unreadableFiles() async throws {
        let root = PdfRootModel.testRoot()
        let broken = try await item(Data("not a pdf".utf8), name: "Broken", in: root)
        let locked = try await item(try Self.pdf([Self.treasurePage], password: "secret"), name: "Locked", in: root)

        for (id, expected) in [(broken, PdfSourceError.unavailable), (locked, PdfSourceError.locked)] {
            await #expect { _ = try await root.tableContent(for: id) } throws: { $0.localizedDescription == expected.localizedDescription }
            await #expect { _ = try await root.sourceContent(for: id) } throws: { $0.localizedDescription == expected.localizedDescription }
            await #expect { _ = try await root.ruleContent(for: id) } throws: { $0.localizedDescription == expected.localizedDescription }
        }
    }

    @Test("Cancelling while the pages are read ends the reading with a cancellation")
    func cancel() async throws {
        let root = PdfRootModel.testRoot()
        let pages = (0..<12).map { _ in Self.treasurePage }
        let id = try await item(try Self.pdf(pages), name: "Long", in: root)

        var reading: Task<Void, any Error>?
        let task = Task { @MainActor in
            _ = try await root.tableContent(for: id) { _ in
                Task { @MainActor in reading?.cancel() }
            }
        }
        reading = task

        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
#endif

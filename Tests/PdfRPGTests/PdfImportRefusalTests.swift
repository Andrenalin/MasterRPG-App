// @copyright André Trettin

#if !os(tvOS)
import CoreGraphics
import CoreRPG
import Foundation
import PDFKit
import Testing

@testable import GeneratorRPG
@testable import PdfRPG

/// PDFs an import cannot work with, and blocks too short to mark a place by.
@MainActor
@Suite("PDF import refusals")
struct PdfImportRefusalTests {
    /// Writes a PDF of one page with a filled rectangle: no text layer.
    private func writePdf(password: String? = nil) throws -> URL {
        let folder = URL.documentsDirectory.appending(path: "PdfRefusal-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "Refused.pdf")
        var box = CGRect(x: 0, y: 0, width: 200, height: 300)
        let options = password.map {
            [kCGPDFContextUserPassword as String: $0, kCGPDFContextOwnerPassword as String: $0 + "-owner"] as CFDictionary
        }
        let context = try #require(CGContext(url as CFURL, mediaBox: &box, options))
        context.beginPDFPage(nil)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 20, y: 20, width: 80, height: 80))
        context.endPDFPage()
        context.closePDF()
        return url
    }

    /// A PDF item whose file stays in its own folder: nothing goes into the module's folder, which other suites count
    /// the files of.
    private func imported(_ url: URL) -> (PdfRootModel, UUID) {
        let root = PdfRootModel.testRoot()
        let itemId = UUID()
        let module = url.deletingLastPathComponent().lastPathComponent
        let file = FileUrl(fileId: itemId, url: url, location: .local, module: module, relativeUrl: nil)
        root.itemController.replace(model: PdfModel(id: itemId, name: "Refused", fileUrl: file), isInsert: true)
        return (root, itemId)
    }

    @Test("A password-protected PDF is refused with its own message")
    func locked() async throws {
        let (root, itemId) = imported(try writePdf(password: "secret"))

        await #expect {
            _ = try await root.readableDocument(for: itemId).pageCount
        } throws: { error in
            if case PdfSourceError.locked = error { true } else { false }
        }
    }

    @Test("A PDF without text is not searched for pictures or tables")
    func scanStopsEarly() async throws {
        let (root, itemId) = imported(try writePdf())
        var steps: Set<AdventurePdfProgress.Step> = []

        let content = try await root.adventureContent(for: itemId, language: .forCurrentLocale()) { progress in
            steps.insert(progress.step)
        }

        #expect(!steps.contains(.extractingPictures))
        #expect(!steps.contains(.readingTables))
        #expect(content.pictures.isEmpty)
        #expect(content.tables.isEmpty)
    }

    @Test("A block of a few characters marks no place in a longer text")
    func shortBlocks() {
        let text = "Der Ork hat 1 TP und sieht hungrig aus."
        let long = CGRect(x: 0, y: 50, width: 100, height: 10)
        let section = AdventureTextSection(
            title: "Ork", content: text, firstPage: 1, lastPage: 1,
            regions: [
                AdventureTextRegion(page: 1, bounds: CGRect(x: 0, y: 0, width: 5, height: 5), text: "1", isTitle: false),
                AdventureTextRegion(page: 1, bounds: long, text: text, isTitle: false)
            ]
        )
        let report = AdventureTextReport(
            pages: [], issues: [], language: "de", languageConfidence: 1, removedRunningLines: [], continuedParagraphs: 0,
            pictureTitleCount: 0
        )
        let book = AdventureText(sections: [section], report: report)
        let classification = book.classified()

        let areas = PdfPageArea.areas(ofSegments: classification.segments.indices, in: book, classification: classification)

        #expect(!areas.isEmpty)
        #expect(areas.allSatisfy { $0.rect == long })
    }
}
#endif

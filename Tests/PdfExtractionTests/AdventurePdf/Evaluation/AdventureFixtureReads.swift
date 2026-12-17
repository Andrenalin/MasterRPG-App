// @copyright André Trettin

#if !os(tvOS)

import Foundation
import PDFKit

@testable import GeneratorRPG

/// The text of a fixture PDF, read once for the whole test run. Several suites read the same book (the truth, the reference,
/// the completeness, the text kinds, the pictures …); Vision reads every page of it, which takes minutes for the long books, so
/// reading it again for each test made the long books run into the time limit. The first test that asks starts the read, the
/// others wait for it and get the same text. `AdventureText` is a value: nothing a test does to its copy changes the others.
actor AdventureFixtureReads {
    static let shared = AdventureFixtureReads()

    private struct Key: Hashable {
        var name: String
        var pdfIndex: Int
        var readsImageText: Bool
    }

    private var reads: [Key: Task<AdventureText, any Error>] = [:]

    /// The text of the PDF `pdfIndex` of the export `name`, with the text of pictures read by Vision or without.
    func text(named name: String, pdfIndex: Int = 0, readsImageText: Bool = true) async throws -> AdventureText {
        let key = Key(name: name, pdfIndex: pdfIndex, readsImageText: readsImageText)
        if let running = reads[key] { return try await running.value }
        let task = Task {
            let document = try AdventureGmzFixture.load(named: name).document(at: pdfIndex)
            return try await AdventurePdfText.read(PdfPageTextReader.ReadOnlyDocument(document: document), readsImageText: readsImageText)
        }
        reads[key] = task
        return try await task.value
    }
}

#endif

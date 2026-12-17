// @copyright André Trettin

#if !os(tvOS)

import Testing

@testable import GeneratorRPG

@Suite("Extract information after an import")
struct ImportedSummaryExtractorTests {
    private func german() -> OutputLanguage { OutputLanguage.supported.first { $0.id == "de" }! }
    private func english() -> OutputLanguage { OutputLanguage.supported.first { $0.id == "en" }! }

    private let analysis = TableSummaryAnalysis(
        title: "Höhlenbeute", description: "Beute aus einer Höhle.", tags: ["Beute", "Höhle", "Gold"]
    )

    @MainActor
    private func change(
        name: String = "Tabelle 1", description: String = "Von Seite 4 aus Regeln.", tags: [String] = [],
        note: String = "Von Seite 4 aus Regeln.", checks: [String] = []
    ) -> BatchSummaryMerge.Change {
        ImportedSummaryExtractor.change(
            for: analysis, existingName: name, existingDescription: description, existingTags: tags, note: note, checks: checks
        )
    }

    @Test("The description is the generated one with the source note under it")
    @MainActor
    func descriptionWithNote() {
        #expect(change().description == "Beute aus einer Höhle.\nVon Seite 4 aus Regeln.")
    }

    @Test("What to check stays under the source note")
    @MainActor
    func checksStay() {
        let result = change(checks: ["Check the table: no entry for the roll 3."])
        #expect(result.description == "Beute aus einer Höhle.\nVon Seite 4 aus Regeln.\nCheck the table: no entry for the roll 3.")
    }

    @Test("The old description is replaced, whatever it said")
    @MainActor
    func replacesOld() {
        let result = change(description: "Munition\nVon Seite 4 aus Regeln.\nCheck the table: no entry for the roll 3.")
        #expect(result.description?.hasPrefix("Beute aus einer Höhle.") == true)
        #expect(result.description?.contains("Munition") == false)
    }

    @Test("The tags are replaced; the name is only filled when empty")
    @MainActor
    func tagsAndName() {
        #expect(change(tags: ["Alt"]).tags == ["Beute", "Höhle", "Gold"])
        #expect(change().name == nil)
        #expect(change(name: " ").name == "Höhlenbeute")
    }

    @Test("An empty generated description leaves the description of the import")
    @MainActor
    func emptyGenerated() {
        let empty = TableSummaryAnalysis(title: "X", description: " ", tags: ["A", "B", "C"])
        let result = ImportedSummaryExtractor.change(
            for: empty, existingName: "N", existingDescription: "Alt", existingTags: [], note: "Note", checks: []
        )
        #expect(result.description == nil)
    }

    @Test("The source note is written in the language of the document")
    func note() {
        #expect(ImportedSourceNote.text(page: 4, pdfName: "Regeln", language: german()) == "Von Seite 4 aus Regeln.")
        #expect(ImportedSourceNote.text(page: 4, pdfName: "Rules", language: english()) == "From page 4 of Rules.")
        #expect(ImportedSourceNote.text(page: nil, pdfName: "Rules", language: english()) == "From Rules.")
        #expect(ImportedSourceNote.text(page: 4, pdfName: " ", language: english()) == "From page 4 of a PDF.")
        #expect(ImportedSourceNote.text(page: nil, pdfName: "", language: german()) == "Aus einem PDF.")
        for language in OutputLanguage.supported {
            #expect(ImportedSourceNote.text(page: 12, pdfName: "X", language: language).contains("12"))
        }
    }

    @Test("A text is recognized as German or English, an unclear one is not a language")
    func languageOfText() async {
        let germanText = "Der Held betritt die dunkle Höhle und findet dort einen alten Schatz, der von Goblins bewacht wird."
        let englishText = "The hero enters the dark cave and finds an old treasure that is guarded by goblins."
        #expect(await PdfDocumentLanguage.language(of: germanText)?.id == "de")
        #expect(await PdfDocumentLanguage.language(of: englishText)?.id == "en")
        #expect(await PdfDocumentLanguage.language(of: "  \n ") == nil)
    }
}

#endif

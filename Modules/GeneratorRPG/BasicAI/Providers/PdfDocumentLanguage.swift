// @copyright André Trettin

#if !os(tvOS)

import Foundation
import NaturalLanguage
import PDFKit

/// The language a PDF is written in, so what an import generates for its items (name, description, tags, the note where the
/// item comes from) is in the language of the document and not in the language of the app.
public enum PdfDocumentLanguage {
    /// How much text is read to recognize the language, and from how many pages.
    static let maximumCharacters = 20_000
    static let maximumPages = 40

    /// Least probability of the dominant language before the text counts as written in it.
    static let minimumConfidence = 0.5

    /// The output language of the document: the language its text is written in when the model can write it
    /// (`OutputLanguage.supported`), else the language of the app.
    ///
    /// Reads the text of the first pages, which is PDFKit work: it leaves the caller's actor, and stops when the caller is
    /// cancelled (the app's language is the answer then).
    @concurrent
    public static func detect(in document: sending PDFDocument) async -> OutputLanguage {
        var text = ""
        for index in 0..<min(document.pageCount, maximumPages) {
            guard !Task.isCancelled else { return .forCurrentLocale() }
            if let pageText = document.page(at: index)?.string { text += pageText + "\n" }
            if text.count >= maximumCharacters { break }
        }
        return await language(of: text) ?? .forCurrentLocale()
    }

    /// The output language of a PDF whose text is read already, so the file is not loaded a second time for it.
    @concurrent
    public static func detect(in text: AdventureText) async -> OutputLanguage {
        let written = text.sections.map { $0.title + "\n" + $0.content }.joined(separator: "\n")
        return await language(of: written) ?? .forCurrentLocale()
    }

    /// The supported language `text` is written in, `nil` when it is not clear or not one the model writes.
    @concurrent
    static func language(of text: String) async -> OutputLanguage? {
        let sample = String(text.prefix(maximumCharacters))
        guard !sample.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first, best.value >= minimumConfidence else { return nil }
        // "pt-BR" and "zh-Hans" style identifiers: the language part decides.
        let code = best.key.rawValue.split(separator: "-").first.map(String.init) ?? best.key.rawValue
        return OutputLanguage.supported.first { $0.id == code }
    }
}

/// The line an import adds under a generated description: where the item comes from, written in the language of the
/// document ("From page 4 of Rules."). Own table instead of the string catalog, because the language is the document's
/// and not the app's.
public enum ImportedSourceNote {
    /// `page` is the 1-based page; `nil` for an item that does not come from one page (an adventure, a character sheet).
    /// `pdfName` is the name of the PDF item, empty when it has none.
    public static func text(page: Int?, pdfName: String, language: OutputLanguage) -> String {
        let name = pdfName.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = words(for: language.id)
        switch (page, name.isEmpty) {
        case let (page?, false): return words.pageOfName(page, name)
        case let (page?, true): return words.page(page)
        case (nil, false): return words.name(name)
        case (nil, true): return words.pdf
        }
    }

    private struct Words {
        var pageOfName: (Int, String) -> String
        var page: (Int) -> String
        var name: (String) -> String
        var pdf: String
    }

    private static func words(for code: String) -> Words {
        switch code {
        case "de": Words(pageOfName: { "Von Seite \($0) aus \($1)." }, page: { "Von Seite \($0) eines PDFs." }, name: { "Aus \($0)." }, pdf: "Aus einem PDF.")
        case "fr": Words(pageOfName: { "Page \($0) de \($1)." }, page: { "Page \($0) d’un PDF." }, name: { "Tiré de \($0)." }, pdf: "Tiré d’un PDF.")
        case "es": Words(pageOfName: { "De la página \($0) de \($1)." }, page: { "De la página \($0) de un PDF." }, name: { "De \($0)." }, pdf: "De un PDF.")
        case "it": Words(pageOfName: { "Dalla pagina \($0) di \($1)." }, page: { "Dalla pagina \($0) di un PDF." }, name: { "Da \($0)." }, pdf: "Da un PDF.")
        case "pt": Words(pageOfName: { "Da página \($0) de \($1)." }, page: { "Da página \($0) de um PDF." }, name: { "De \($0)." }, pdf: "De um PDF.")
        case "nl": Words(pageOfName: { "Van pagina \($0) van \($1)." }, page: { "Van pagina \($0) van een pdf." }, name: { "Uit \($0)." }, pdf: "Uit een pdf.")
        case "pl": Words(pageOfName: { "Ze strony \($0) dokumentu \($1)." }, page: { "Ze strony \($0) pliku PDF." }, name: { "Z dokumentu \($0)." }, pdf: "Z pliku PDF.")
        case "ja": Words(pageOfName: { "\($1) の \($0) ページより。" }, page: { "PDF の \($0) ページより。" }, name: { "\($0) より。" }, pdf: "PDF より。")
        default: Words(pageOfName: { "From page \($0) of \($1)." }, page: { "From page \($0) of a PDF." }, name: { "From \($0)." }, pdf: "From a PDF.")
        }
    }
}

#endif

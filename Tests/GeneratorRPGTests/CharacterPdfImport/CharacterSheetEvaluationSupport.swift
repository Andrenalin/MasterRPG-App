// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import RPGResourcesDebug
import Testing
import Vision

@testable import GeneratorRPG

// MARK: - Ground truth

/// The reference's structure for a sheet, as JSON:
///
///     { "sections": [ { "title": "", "entries": [
///         { "name": "Name" }, { "name": "Stärke", "kind": "number", "dice": true } ] } ] }
///
/// `kind` is `text` (default), `number`, `decimal` or `selection`.
struct CharacterSheetTemplateFile: Decodable {
    struct Section: Decodable {
        var title: String?
        var entries: [Entry]
    }

    struct Entry: Decodable {
        var name: String
        var kind: String?
        var dice: Bool?
        var example: String?
    }

    var sections: [Section]

    var template: CharacterTemplate {
        CharacterTemplate(sections: sections.map { section in
            CharacterTemplate.Section(title: section.title ?? "", entries: section.entries.map {
                CharacterTemplate.Entry(
                    name: $0.name,
                    kind: $0.kind.flatMap(CharacterTemplate.ValueKind.init(rawValue:)) ?? .text,
                    supportsDice: $0.dice ?? false,
                    example: $0.example ?? ""
                )
            })
        })
    }
}

/// The values one sheet gives, as JSON next to the sheet (`<name>.expected.json`):
///
///     { "language": "German",
///       "expected": { "Name": "Brakka", "Rasse": ["Zwerg", "Dwarf"], "Stärke": 17 },
///       "template": { ... } }
///
/// A value is a string, a number or a list of accepted spellings. A template entry that is not
/// listed under `expected` is one the sheet does not give: it has to stay empty. `template` is
/// optional; without it `character-sheets-template.json` of the folder is used.
struct CharacterSheetExpectation: Decodable {
    var language: String?
    var template: CharacterSheetTemplateFile?
    var expected: [String: AcceptedValues]
    /// Template entries that are not scored: the sheet has a value that cannot be read with
    /// certainty (handwriting, a rune font), so neither a value nor an empty entry is wrong.
    var ignore: [String]?

    struct AcceptedValues: Decodable, Equatable {
        let values: [String]

        init(_ values: [String]) {
            self.values = values
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let text = try? container.decode(String.self) {
                values = [text]
            } else if let list = try? container.decode([String].self) {
                values = list
            } else if let number = try? container.decode(Int.self) {
                values = [String(number)]
            } else if let number = try? container.decode(Double.self) {
                values = [String(number)]
            } else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "A value is a string, a number or a list of strings")
            }
        }
    }
}

// MARK: - Sheets on disk

/// One real sheet of the private evaluation folder.
struct CharacterSheetFile: Sendable, CustomTestStringConvertible {
    let url: URL

    var name: String { url.deletingPathExtension().lastPathComponent }
    var isImage: Bool { CharacterSheetLibrary.imageExtensions.contains(url.pathExtension.lowercased()) }
    var expectationUrl: URL { url.deletingPathExtension().appendingPathExtension("expected.json") }
    var draftUrl: URL { CharacterSheetLibrary.sourceDirectory.appending(path: "\(name).expected.draft.json") }
    var textDumpUrl: URL { CharacterSheetLibrary.sourceDirectory.appending(path: "\(name).text.txt") }
    var testDescription: String { url.lastPathComponent }
}

/// The folder with the real sheets: PDFs and photos of sheets, each with an `.expected.json`.
/// They are the `CharacterSheets` folder of `RPGResourcesDebug` (Git LFS), so they are in the test
/// bundle on CI too. `TEST_RUNNER_CHARACTER_PDF_IMPORT_EVAL_DIRECTORY` points at another folder.
enum CharacterSheetLibrary {
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic"]
    static let sheetExtensions: Set<String> = imageExtensions.union(["pdf"])

    static var files: [URL] {
        if let path = ProcessInfo.processInfo.environment["CHARACTER_PDF_IMPORT_EVAL_DIRECTORY"], !path.isEmpty {
            return (try? FileManager.default.contentsOfDirectory(at: URL(filePath: path, directoryHint: .isDirectory), includingPropertiesForKeys: nil)) ?? []
        }
        return ResourcesDebug.characterSheetFileUrls
    }

    /// Where drafts and text dumps are written: the source folder, not the test bundle.
    static var sourceDirectory: URL {
        if let path = ProcessInfo.processInfo.environment["CHARACTER_PDF_IMPORT_EVAL_DIRECTORY"], !path.isEmpty {
            return URL(filePath: path, directoryHint: .isDirectory)
        }
        // .../Tests/GeneratorRPGTests/CharacterPdfImport/<this file> -> the repository root.
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return root.appending(path: "Resources/RPGResourcesDebug/Resources/CharacterSheets", directoryHint: .isDirectory)
    }

    static var sheets: [CharacterSheetFile] {
        files
            .filter { sheetExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map(CharacterSheetFile.init)
    }

    static var hasSheets: Bool { !sheets.isEmpty }

    static var defaultTemplate: CharacterTemplate? {
        guard let url = files.first(where: { $0.lastPathComponent == "character-sheets-template.json" }),
              let data = try? Data(contentsOf: url) else { return nil }
        return (try? JSONDecoder().decode(CharacterSheetTemplateFile.self, from: data))?.template
    }

    static func expectation(for sheet: CharacterSheetFile) throws -> CharacterSheetExpectation? {
        guard let data = try? Data(contentsOf: sheet.expectationUrl) else { return nil }
        return try JSONDecoder().decode(CharacterSheetExpectation.self, from: data)
    }
}

// MARK: - Where the text comes from

/// How the sheet is made, which decides where its values can come from.
enum CharacterSheetKind: String, Sendable, CaseIterable {
    /// A PDF with filled form fields (AcroForm): the values are structured data.
    case form
    /// A PDF with a text layer and no form fields: label and value follow each other as text.
    case flat
    /// A PDF whose pages are pictures: no text layer, only OCR can read it.
    case scan
    /// A photo of a sheet (JPEG, PNG, HEIC).
    case photo
}

/// The text a sheet is read from, per source.
struct CharacterSheetText: Sendable {
    var kind: CharacterSheetKind
    var pageCount: Int
    /// What the shipped import reads today (`CharacterPdfPageReader`); empty for a photo.
    var shippedPages: [CharacterPdfPage]
    /// The rows of `CharacterSheetTextReader`: text layer and form fields by position, or OCR.
    var layoutPages: [CharacterPdfPage]
    /// Filled text fields of the PDF form.
    var formFields: [String]

    var shippedCharacterCount: Int { shippedPages.reduce(0) { $0 + $1.text.count } }
    var layoutText: String { layoutPages.map(\.text).joined(separator: "\n") }
    var shippedText: String { shippedPages.map(\.text).joined(separator: "\n") }
}

enum CharacterSheetTextSource {
    @MainActor
    static func text(of sheet: CharacterSheetFile) async throws -> CharacterSheetText {
        if sheet.isImage {
            let read = try await CharacterSheetTextReader.pages(ofImageAt: sheet.url)
            return CharacterSheetText(kind: .photo, pageCount: 1, shippedPages: [], layoutPages: read.pages, formFields: [])
        }
        guard let document = PDFDocument(url: sheet.url) else { throw CharacterSheetEvaluationError.unreadable(sheet.url.lastPathComponent) }
        let shipped = (try? await CharacterPdfPageReader.pages(of: document, pageLimit: CharacterSheetTextReader.pageLimit)) ?? []
        let read = try await CharacterSheetTextReader.pages(of: document)
        let fields = formFields(of: document)
        let kind: CharacterSheetKind = read.source == .ocr ? .scan : (read.formFieldCount >= CharacterSheetTextReader.minimumFormFields ? .form : .flat)
        return CharacterSheetText(kind: kind, pageCount: document.pageCount, shippedPages: shipped, layoutPages: read.pages, formFields: fields)
    }

    /// The filled text and choice fields of a PDF form (their values; the names are leftovers of
    /// the form's tool, `TextField7[6]`).
    static func formFields(of document: PDFDocument) -> [String] {
        var fields: [String] = []
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            for annotation in page.annotations where annotation.widgetFieldType == .text || annotation.widgetFieldType == .choice {
                let value = (annotation.widgetStringValue ?? annotation.contents ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { fields.append(value) }
            }
        }
        return fields
    }
}

enum CharacterSheetEvaluationError: Error, CustomStringConvertible {
    case unreadable(String)

    var description: String {
        switch self {
        case .unreadable(let name): "Cannot open \(name)"
        }
    }
}

// MARK: - Scoring

/// What one import run got right, wrong and made up against the sheet's ground truth.
struct CharacterImportScore: Equatable {
    /// Expected entries with an accepted value.
    var right: [String] = []
    /// Expected entries with another value: `name = got`.
    var wrong: [String] = []
    /// Expected entries that stayed empty.
    var missing: [String] = []
    /// Template entries the sheet gives no value for that got one anyway: `name = got`.
    var invented: [String] = []
    /// Values the import added beyond the template.
    var extras = 0

    var errorCount: Int { wrong.count + invented.count }
    /// Right values among all the values the import gave for template entries.
    var precision: Double {
        let given = right.count + errorCount
        return given == 0 ? 1 : Double(right.count) / Double(given)
    }
    var isClean: Bool { errorCount == 0 }
}

enum CharacterImportScoring {
    struct Found: Equatable {
        let name: String
        let value: String
        let isExtra: Bool
    }

    /// `text` compared without case, accents and spacing, a decimal comma as a point, and
    /// without a trailing punctuation mark.
    static func normalized(_ text: String) -> String {
        var result = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        result = result.replacing(#/(\d),(\d)/#) { "\($0.output.1).\($0.output.2)" }
        result = result.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while let last = result.last, ".,:;".contains(last) { result.removeLast() }
        return result
    }

    static func score(expected: [String: [String]], ignored: [String] = [], found: [Found]) -> CharacterImportScore {
        let expectedByKey = Dictionary(expected.map { (normalized($0.key), ($0.key, $0.value)) }, uniquingKeysWith: { first, _ in first })
        let ignoredKeys = Set(ignored.map(normalized))
        var score = CharacterImportScore()
        var seen: Set<String> = []
        for entry in found {
            if entry.isExtra {
                score.extras += 1
                continue
            }
            let key = normalized(entry.name)
            if ignoredKeys.contains(key) { continue }
            let got = normalized(CharacterImportVerifier.labelsOnly(entry.value))
            seen.insert(key)
            guard let (name, accepted) = expectedByKey[key] else {
                score.invented.append("\(entry.name) = \(entry.value)")
                continue
            }
            if accepted.contains(where: { normalized($0) == got }) {
                score.right.append(name)
            } else {
                score.wrong.append("\(name) = \(entry.value)")
            }
        }
        score.missing = expectedByKey.filter { !seen.contains($0.key) }.map(\.value.0).sorted()
        return score
    }

    /// Whether `value` stands in `text` (normalized); a number only as a whole number, so "1"
    /// is not found in "14".
    static func isPresent(_ value: String, in text: String) -> Bool {
        let needle = normalized(value)
        guard !needle.isEmpty else { return false }
        let haystack = normalized(text)
        let isNumber = needle.allSatisfy { $0.isNumber || $0 == "." || $0 == "-" }
        var searchStart = haystack.startIndex
        while let range = haystack.range(of: needle, range: searchStart..<haystack.endIndex) {
            if !isNumber { return true }
            let before = range.lowerBound > haystack.startIndex ? haystack[haystack.index(before: range.lowerBound)] : nil
            let after = range.upperBound < haystack.endIndex ? haystack[range.upperBound] : nil
            if !(before?.isNumber ?? false) && !(after?.isNumber ?? false) { return true }
            searchStart = range.upperBound
        }
        return false
    }

    /// The expected entries whose value is found in `text`.
    static func available(expected: [String: [String]], in text: String) -> [String] {
        expected.filter { $0.value.contains { isPresent($0, in: text) } }.map(\.key).sorted()
    }
}

#endif

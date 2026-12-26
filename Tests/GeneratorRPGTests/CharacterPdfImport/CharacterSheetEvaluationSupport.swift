// @copyright André Trettin

#if !os(tvOS)

import Foundation
import RPGResourcesDebug
import Testing

// MARK: - The sheets

/// One real sheet of the private evaluation folder.
struct CharacterSheetFile: Sendable, CustomTestStringConvertible {
    let url: URL

    var name: String { url.deletingPathExtension().lastPathComponent }
    var isImage: Bool { CharacterSheetLibrary.imageExtensions.contains(url.pathExtension.lowercased()) }
    var testDescription: String { url.lastPathComponent }
}

/// The folder with the real sheets: PDFs and photos of sheets, each with a `.pairs.json`.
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

    static var sheets: [CharacterSheetFile] {
        files
            .filter { sheetExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map(CharacterSheetFile.init)
    }

    static var hasSheets: Bool { !sheets.isEmpty }
}

/// The evaluations run on request: `TEST_RUNNER_CHARACTER_PDF_IMPORT_EVAL=1`. Each fails without sheets, so a requested
/// one cannot end green without having read any.
enum CharacterSheetEvaluationConfiguration {
    static var isEnabled: Bool {
        ProcessInfo.processInfo.environment["CHARACTER_PDF_IMPORT_EVAL"] == "1"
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

// MARK: - Comparing

enum CharacterImportScoring {
    /// `text` compared without case, accents and spacing, a decimal comma as a point, and
    /// without a trailing punctuation mark.
    static func normalized(_ text: String) -> String {
        var result = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        result = result.replacing(#/(\d),(\d)/#) { "\($0.output.1).\($0.output.2)" }
        result = result.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while let last = result.last, ".,:;".contains(last) { result.removeLast() }
        return result
    }
}

#endif

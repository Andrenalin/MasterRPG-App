// @copyright André Trettin

import Foundation
import RPGResourcesDebug

/// The bundle of this test target. The big PDF fixtures live here (`Fixtures/`), not in RPGResourcesDebug, so the
/// other test targets and every debug build don't copy them.
private final class PdfExtractionBundleToken {}

extension ResourcesDebug {
    /// The bundle with the `AbenteuerPDFextractor` and `TablePDFExtractor` fixtures.
    static let pdfExtractionBundle = Bundle(for: PdfExtractionBundleToken.self)

    /// The `.gmz` exports of the `AbenteuerPDFextractor` folder: adventures whose PDF is embedded in
    /// the export. Fixtures of the Adventure from PDF import only (their titles are pictures and
    /// outlines). The bundle may keep the folder or flatten it.
    static func adventurePdfFixtureUrl(named name: String) -> URL? {
        pdfExtractionFixtureUrl(named: name, extension: "gmz", folder: "AbenteuerPDFextractor")
    }

    /// The page truth of an `AbenteuerPDFextractor` fixture (`<name>.truth.txt`): the text a person
    /// reads off each page, in reading order. The bundle may keep the folder or flatten it.
    static func adventurePdfTruthUrl(named name: String) -> URL? {
        pdfExtractionFixtureUrl(named: name + ".truth", extension: "txt", folder: "AbenteuerPDFextractor")
    }

    /// A file of the `TablePDFExtractor` folder: the rule book "Dungeonslayers 4" (`pdf`) and the tables somebody
    /// made from it by hand (`TablesRefrences.gmz`), the fixtures of the Table from PDF import. The bundle may
    /// keep the folder or flatten it.
    static func tablePdfFixtureUrl(named name: String, extension fileExtension: String) -> URL? {
        pdfExtractionFixtureUrl(named: name, extension: fileExtension, folder: "TablePDFExtractor")
    }

    /// Names are compared in composed Unicode form because the bundle can store "ü" decomposed.
    private static func pdfExtractionFixtureUrl(named name: String, extension fileExtension: String, folder: String) -> URL? {
        let wanted = name.precomposedStringWithCanonicalMapping
        let bundle = pdfExtractionBundle
        let nested = bundle.urls(forResourcesWithExtension: fileExtension, subdirectory: folder) ?? []
        let flat = bundle.urls(forResourcesWithExtension: fileExtension, subdirectory: nil) ?? []
        return (nested + flat).first {
            $0.deletingPathExtension().lastPathComponent.precomposedStringWithCanonicalMapping == wanted
        }
    }
}

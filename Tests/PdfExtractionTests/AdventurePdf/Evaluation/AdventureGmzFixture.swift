// @copyright André Trettin

#if !os(tvOS)

import Foundation
import PDFKit
import RPGResourcesDebug

/// An entry of an Adventure somebody wrote by hand in the app from a PDF.
struct AdventureReferenceEntry: Sendable {
    var adventure: String
    var name: String
    var content: String
}

/// What a `.gmz` export of the app holds that the evaluation needs: the PDFs, and the Adventures
/// (entries with name and text) that were made from them by hand.
///
/// The export is framed: a first header (12 bytes), then for each module a header (counter, token,
/// version, 4 bytes each, little endian) and `counter` items, each as (size, token) and its data.
/// A file (token 10001) belongs to the item after it. PDFs are the files of the PDF module,
/// Adventures are items of the Adventure module. The tokens are the module tokens of the app
/// (`ItemDataExportModel`).
struct AdventureGmzFixture: Sendable {
    static let pdfModuleToken = 11
    static let adventureModuleToken = 4
    private static let itemToken = 10_000
    private static let fileToken = 10_001

    /// The PDFs of the export, in the order of the export.
    var pdfs: [Data] = []
    var entries: [AdventureReferenceEntry] = []

    enum LoadError: Error { case missing(String), damaged(String) }

    static func load(named name: String) throws -> AdventureGmzFixture {
        guard let url = ResourcesDebug.adventurePdfFixtureUrl(named: name) else { throw LoadError.missing(name) }
        return try parse(Data(contentsOf: url, options: .mappedIfSafe), name: name)
    }

    static func parse(_ data: Data, name: String) throws -> AdventureGmzFixture {
        var fixture = AdventureGmzFixture()
        var offset = 12
        func word(_ at: Int) throws -> Int {
            guard at + 4 <= data.count else { throw LoadError.damaged(name) }
            return (0..<4).reduce(0) { $0 | Int(data[data.startIndex + at + $1]) << (8 * $1) }
        }
        while offset + 12 <= data.count {
            let counter = try word(offset)
            let token = try word(offset + 4)
            offset += 12
            var items = 0
            while items < counter {
                let size = try word(offset)
                let itemKind = try word(offset + 4)
                offset += 8
                guard offset + size <= data.count else { throw LoadError.damaged(name) }
                let block = data.subdata(in: (data.startIndex + offset)..<(data.startIndex + offset + size))
                offset += size
                if itemKind == itemToken {
                    items += 1
                    if token == adventureModuleToken { fixture.entries += entries(of: block) }
                } else if itemKind == fileToken, token == pdfModuleToken, block.starts(with: Data("%PDF-".utf8)) {
                    fixture.pdfs.append(block)
                }
            }
        }
        return fixture
    }

    func document(at index: Int) throws -> PDFDocument {
        guard pdfs.indices.contains(index), let document = PDFDocument(data: pdfs[index]) else { throw LoadError.damaged("PDF \(index)") }
        return document
    }

    // MARK: - Adventure JSON

    /// Text values are stored as a CRDT value (`{"_crdtValue": {"_storage": {"value": …}}}`) or plain.
    private static func string(_ any: Any?) -> String? {
        if let string = any as? String { return string }
        let storage = ((any as? [String: Any])?["_crdtValue"] as? [String: Any])?["_storage"] as? [String: Any]
        return storage?["value"] as? String
    }

    private static func entries(of block: Data) -> [AdventureReferenceEntry] {
        guard let json = try? JSONSerialization.jsonObject(with: block) as? [String: Any] else { return [] }
        let adventure = string(json["_name_"]) ?? ""
        let list = (json["_entries_"] as? [String: Any])?["_value"] as? [[String: Any]] ?? []
        return list.map { AdventureReferenceEntry(adventure: adventure, name: string($0["name"]) ?? "", content: string($0["content"]) ?? "") }
    }
}

#endif

// @copyright André Trettin

import DiceRPG
import Foundation
import PdfRPG
import Testing

@testable import CoreRPG
@testable import TableRPG

/// `.gmz` bytes come from files and from peers: broken ones fail the import or lose one item, never more.
@MainActor
@Suite("Malformed gmz import")
struct GmzMalformedImportTests {
    private let root = TableRootModel.testRoot(diceRoot: DiceRootModel.testRoot(), pdfRoot: PdfRootModel.testRoot())

    private func bytes(_ value: Int) -> Data {
        var little = UInt32(value).littleEndian
        return Data(bytes: &little, count: 4)
    }

    private func moduleHeader(count: Int) -> Data {
        bytes(count) + bytes(NetworkModules.table.rawValue) + bytes(root.itemController.itemDataModel.version)
    }

    private func block(_ data: Data, token: Int = ExportDataToken.item.rawValue, size: Int? = nil) -> Data {
        bytes(size ?? data.count) + bytes(token) + data
    }

    private func table(_ id: UUID) throws -> Data {
        try JSONCoding.encoder.encode(TableModel(id: id, name: "Loot", entries: []))
    }

    @discardableResult
    private func importBytes(_ data: Data) async throws -> ItemDataImportModel {
        let importModel = ItemDataImportModel()
        importModel.importMode = .merge
        let stream = InputStream(data: data)
        stream.open()
        defer { stream.close() }
        try await root.importController.importStream(from: stream, forceSave: true, importModel: importModel)
        return importModel
    }

    private func isImported(_ id: UUID) -> Bool {
        root.itemController.itemSync(for: id) != nil
    }

    @Test("A well-formed stream imports its items")
    func wellFormed() async throws {
        let first = UUID()
        let second = UUID()

        let model = try await importBytes(moduleHeader(count: 2) + block(try table(first)) + block(try table(second)))

        #expect(isImported(first) && isImported(second))
        #expect(model.failedItems == 0)
    }

    @Test("A truncated stream fails and keeps the items before the break", arguments: [1, 40])
    func truncated(missingBytes: Int) async throws {
        let first = UUID()
        let second = UUID()
        let data = moduleHeader(count: 2) + block(try table(first)) + block(try table(second))

        await #expect(throws: ItemDataImportableError.notEnoughData) {
            try await importBytes(data.dropLast(missingBytes))
        }
        #expect(isImported(first))
        #expect(!isImported(second))
    }

    @Test("A stream that stops inside the module header fails")
    func truncatedHeader() async throws {
        await #expect(throws: ItemDataImportableError.notEnoughData) {
            try await importBytes(moduleHeader(count: 1).prefix(6))
        }
    }

    @Test("A block that claims more than the limit fails without being read")
    func oversizedBlock() async throws {
        let id = UUID()
        let data = moduleHeader(count: 1) + block(try table(id), size: InputStream.maxSingleBlockSize + 1)

        await #expect(throws: ItemDataImportableError.notEnoughData) {
            try await importBytes(data)
        }
        #expect(!isImported(id))
    }

    @Test("An unknown block token fails the import")
    func unknownToken() async throws {
        let id = UUID()
        let data = moduleHeader(count: 1) + block(try table(id), token: 12_345)

        await #expect(throws: ItemDataImportableError.unsupportedDataType) {
            try await importBytes(data)
        }
        #expect(!isImported(id))
    }

    @Test("An item that cannot be decoded is counted as failed, and the others are imported")
    func undecodableItem() async throws {
        let first = UUID()
        let second = UUID()
        let data = moduleHeader(count: 3) + block(try table(first)) + block(Data("{\"id\":1}".utf8)) + block(try table(second))

        let model = try await importBytes(data)

        #expect(model.failedItems == 1)
        #expect(model.importedItems == 3)
        #expect(isImported(first) && isImported(second))
    }

    @Test("A file with another header or version is not imported", arguments: [
        (ExportDataToken.item.rawValue, ExportDataToken.version_2024.rawValue),
        (ExportDataToken.counter.rawValue, 99)
    ])
    func wrongFileHeader(token: Int, version: Int) async throws {
        let id = UUID()
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).gmz")
        defer { try? FileManager.default.removeItem(at: url) }
        let header = bytes(1) + bytes(token) + bytes(version)
        try (header + moduleHeader(count: 1) + block(try table(id))).write(to: url)

        await #expect(throws: ItemDataImportableError.notEnoughData) {
            try await root.importController.importUrl(from: url).value
        }
        #expect(!isImported(id))
    }
}

// @copyright André Trettin

import Foundation
import Testing

@testable import CoreRPG

struct FilePersistenceControllerTests {

    @Test func loadSaveInMemory() async throws {
        let sut = FilePersistenceController(name: "MegaTest", persistence: .memory, dataExtension: nil)

        #expect(await sut.load().isEmpty)

        let data = [DataModel(id: UUID(), data: Data())]
        await sut.save(data: data)

        let loadedData = await sut.load()
        try #require(loadedData.count == 1)
        #expect(loadedData[0].id == data[0].id)
        #expect(loadedData[0].data == data[0].data)
    }

    @Test func loadSaveInStore() async throws {
        // A name of its own: `FileBookmarkControllerTests` also persists to "MegaTest.json", and
        // tests run in parallel, so sharing the file made this test's load/save race with theirs.
        let name = "MegaTest-\(UUID().uuidString)"
        let sut = FilePersistenceController(name: name, persistence: .store, dataExtension: nil)
        // Also when a check below ends the test before `remove()`.
        defer { try? FileManager.default.removeItem(at: storeUrl(of: name)) }
        await sut.remove()

        #expect(await sut.load().isEmpty)

        let data = [DataModel(id: UUID(), data: Data())]
        await sut.save(data: data)

        let loadedData = await sut.load()
        try #require(loadedData.count == 1)
        #expect(loadedData[0].id == data[0].id)
        #expect(loadedData[0].data == data[0].data)

        await sut.remove()
        #expect(await sut.load().isEmpty)
    }

    /// Where a `.store` controller of `name` keeps its file.
    private func storeUrl(of name: String) -> URL {
        (FileManager.groupURL ?? URL.documentsDirectory).appending(path: "\(name).json")
    }

    private func backups(of name: String) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: storeUrl(of: name).deletingLastPathComponent(), includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("\(name).json.corrupt-") }
    }

    @Test("A file that does not decode is kept aside, so the next save cannot overwrite it")
    func corruptFileIsKept() async throws {
        let name = "Corrupt-\(UUID().uuidString)"
        let sut = FilePersistenceController(name: name, persistence: .store, dataExtension: nil)
        let url = storeUrl(of: name)
        let garbage = Data("{ not a list".utf8)
        try garbage.write(to: url)
        defer {
            try? FileManager.default.removeItem(at: url)
            (try? backups(of: name))?.forEach { try? FileManager.default.removeItem(at: $0) }
        }

        #expect(await sut.loadIfReadable()?.isEmpty == true)
        let entry = DataModel(id: UUID(), data: Data("new".utf8))
        #expect(await sut.save(data: [entry]))

        let backup = try #require(try backups(of: name).first)
        #expect(try Data(contentsOf: backup) == garbage)
        #expect(await sut.load().map(\.id) == [entry.id])
    }

    @Test("A file that cannot be read is not taken for an empty store")
    func unreadableFileIsNotEmpty() async throws {
        let name = "Unreadable-\(UUID().uuidString)"
        let sut = FilePersistenceController(name: name, persistence: .store, dataExtension: nil)
        // A directory where the file belongs can be listed but not read as data.
        let url = storeUrl(of: name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(await sut.loadIfReadable() == nil, "nil tells a caller not to write the store back")
        #expect(try backups(of: name).isEmpty)
    }

    @Test func externalData() async throws {
        let sut = FilePersistenceController(name: "MegaTest", persistence: .memory, dataExtension: "test")
        try? await sut.removeData(for: "uuid")

        let saveData = String("save").data(using: .utf8)
        try #require(saveData != nil)
        try await sut.saveData(saveData.unsafelyUnwrapped, for: "uuid")

        let loadedData = try await sut.loadData(for: "uuid")
        try #require(loadedData != nil)

        let loadData = String(data: loadedData.unsafelyUnwrapped, encoding: .utf8)
        #expect(loadData == "save")

        try await sut.removeData(for: "uuid")
        let reloaded = try? await sut.loadData(for: "uuid")
        #expect(reloaded == nil)
    }
}

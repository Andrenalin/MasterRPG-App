// @copyright André Trettin

import Foundation
import Testing

@testable import CoreRPG

@Suite("Foundry ZIP archive")
struct FoundryZIPArchiveTests {
    @Test("Reads stored entries and finds matching paths")
    func readsStoredEntries() throws {
        // Given
        let manifest = Data("{\"id\":\"ds4\"}".utf8)
        let archiveData = makeZIP(entries: [
            .stored(path: "ds4/system.json", data: manifest),
            .stored(path: "ds4/packs/items/LOCK", data: Data())
        ])

        // When
        let archive = try FoundryZIPArchive(data: archiveData)
        let jsonPaths = archive.paths { $0.hasSuffix(".json") }

        // Then
        #expect(archive.entryPaths == ["ds4/system.json", "ds4/packs/items/LOCK"])
        #expect(archive.contains(path: "ds4/system.json"))
        #expect(jsonPaths == ["ds4/system.json"])
        #expect(try archive.data(forPath: "ds4/system.json") == manifest)
        #expect(try archive.data(forPath: "missing.json") == nil)
    }

    @Test("Inflates raw Deflate entries")
    func inflatesRawDeflate() throws {
        // Given
        let uncompressed = Data("Foundry rules".utf8)
        let rawDeflate = Data([0x73, 0xCB, 0x2F, 0xCD, 0x4B, 0x29, 0xAA, 0x54, 0x28, 0x2A, 0xCD, 0x49, 0x2D, 0x06, 0x00])
        let archiveData = makeZIP(entries: [
            .deflated(path: "ds4/template.json", compressedData: rawDeflate, uncompressedData: uncompressed)
        ])

        // When
        let archive = try FoundryZIPArchive(data: archiveData)

        // Then
        #expect(try archive.data(forPath: "ds4/template.json") == uncompressed)
    }

    @Test("Rejects unsafe traversal paths")
    func rejectsTraversalPath() {
        let archiveData = makeZIP(entries: [
            .stored(path: "../system.json", data: Data("{}".utf8))
        ])

        #expect(throws: FoundryImportError.self) {
            _ = try FoundryZIPArchive(data: archiveData)
        }
    }

    @Test("Rejects encrypted entries")
    func rejectsEncryption() {
        let archiveData = makeZIP(entries: [
            .stored(path: "ds4/system.json", data: Data("{}".utf8), flags: 0x0001)
        ])

        #expect(throws: FoundryImportError.encryptedArchive) {
            _ = try FoundryZIPArchive(data: archiveData)
        }
    }

    @Test("Enforces the per-entry expanded size limit")
    func enforcesEntrySizeLimit() {
        let archiveData = makeZIP(entries: [
            .stored(path: "ds4/system.json", data: Data("large".utf8))
        ])
        let limits = FoundryImportLimits(maximumEntrySize: 4)

        #expect(throws: FoundryImportError.fileTooLarge(5)) {
            _ = try FoundryZIPArchive(data: archiveData, limits: limits)
        }
    }

    @Test("An archive whose artwork exceeds the rule-data budget still opens (CODE_AUDIT §5.19)")
    func totalSizeFollowsTheArchiveLimitNotTheRuleDataBudget() throws {
        let archiveData = makeZIP(entries: [
            .stored(path: "ds4/system.json", data: Data("{}".utf8)),
            .stored(path: "ds4/art/map.webp", data: Data(repeating: 0x61, count: 64))
        ])
        let limits = FoundryImportLimits(maximumRuleDataSize: 16)

        let archive = try FoundryZIPArchive(data: archiveData, limits: limits)

        #expect(try archive.data(forPath: "ds4/system.json") == Data("{}".utf8))
    }

    enum HostileArchive: String, CaseIterable, Sendable {
        case absolutePath, windowsDrive, backslashPath, dotComponent, doubleSlash, emptyName
        case duplicatePath, sameNameInAnotherUnicodeForm
        case symbolicLink
        case zip64ExtraField, zip64Sizes, zip64EntryCount
        case tooManyEntries, tooLargeInTotal, storedSizesDiffer, otherLocalPath, unknownCompression, truncated

        /// A part of the error each case is refused with.
        var reason: String {
            switch self {
            case .absolutePath, .backslashPath, .dotComponent, .doubleSlash: "is unsafe"
            case .windowsDrive: "is absolute"
            case .emptyName: "must have a path"
            case .duplicatePath, .sameNameInAnotherUnicodeForm: "duplicate path"
            case .symbolicLink: "Symbolic link"
            case .zip64ExtraField, .zip64Sizes: "ZIP64 entries"
            case .zip64EntryCount: "ZIP64 archives"
            case .tooManyEntries: "tooManyDocuments(3)"
            case .tooLargeInTotal: "fileTooLarge(1400)"
            case .storedSizesDiffer: "inconsistent sizes"
            case .otherLocalPath: "mismatched local and central paths"
            case .unknownCompression: "unsupportedZIPCompression(14)"
            case .truncated: "end-of-central-directory"
            }
        }

        fileprivate var data: Data {
            let json = Data("{}".utf8)
            func one(_ path: String) -> Data { makeZIP(entries: [.stored(path: path, data: json)]) }
            var entry = ZIPFixtureEntry.stored(path: "ds4/system.json", data: json)
            switch self {
            case .absolutePath: return one("/etc/passwd")
            case .windowsDrive: return one("C:/Windows/system.json")
            case .backslashPath: return one("ds4\\..\\system.json")
            case .dotComponent: return one("ds4/./system.json")
            case .doubleSlash: return one("ds4//system.json")
            case .emptyName: return one("")
            case .duplicatePath: return makeZIP(entries: [entry, entry])
            case .sameNameInAnotherUnicodeForm:
                return makeZIP(entries: [.stored(path: "ds4/\u{00E4}.json", data: json), .stored(path: "ds4/a\u{0308}.json", data: json)])
            case .symbolicLink:
                // Made on Unix (3), file type symlink (0xA000) in the upper half of the attributes.
                entry.versionMadeBy = 3 << 8 | 20
                entry.externalAttributes = 0xA1FF << 16
            case .zip64ExtraField: entry.extra = Data([0x01, 0x00, 0x00, 0x00])
            case .zip64Sizes: entry.declaredSizes = (.max, .max)
            case .zip64EntryCount: return makeZIP(entries: [entry], declaredEntryCount: .max)
            case .tooManyEntries: return makeZIP(entries: [entry, .stored(path: "ds4/two.json", data: json), .stored(path: "ds4/three.json", data: json)])
            case .tooLargeInTotal:
                // Small in the archive, 700 bytes each by their own account.
                return makeZIP(entries: (0..<2).map {
                    var bomb = ZIPFixtureEntry.deflated(path: "ds4/\($0).json", compressedData: json, uncompressedData: json)
                    bomb.declaredSizes = (2, 700)
                    return bomb
                })
            case .storedSizesDiffer: entry.declaredSizes = (2, 500)
            case .otherLocalPath: entry.localPath = "ds4/sneaky.json"
            case .unknownCompression: entry.method = 14
            case .truncated: return makeZIP(entries: [entry]).dropLast(5)
            }
            return makeZIP(entries: [entry])
        }
    }

    @Test("Refuses an archive that could write outside, run a link, or claims more than it holds", arguments: HostileArchive.allCases)
    func refusesHostileArchive(kind: HostileArchive) {
        let limits = FoundryImportLimits(maximumArchiveSize: 1_000, maximumDocumentCount: 2)

        // The reason too: another guard must not stand in for the one a case is about.
        #expect {
            _ = try FoundryZIPArchive(data: kind.data, limits: limits)
        } throws: { error in
            String(describing: error).contains(kind.reason)
        }
    }

    @Test("The limits of the hostile cases let an honest archive through")
    func honestArchivePassesTheSameLimits() throws {
        let limits = FoundryImportLimits(maximumArchiveSize: 1_000, maximumDocumentCount: 2)
        let data = makeZIP(entries: [.stored(path: "ds4/system.json", data: Data("{}".utf8))])

        #expect(try FoundryZIPArchive(data: data, limits: limits).entryPaths == ["ds4/system.json"])
    }

    @Test("An entry that unpacks to another size than it claims is not handed out", arguments: [UInt32(4), 400])
    func lyingDeflateSize(claimed: UInt32) throws {
        let rawDeflate = Data([0x73, 0xCB, 0x2F, 0xCD, 0x4B, 0x29, 0xAA, 0x54, 0x28, 0x2A, 0xCD, 0x49, 0x2D, 0x06, 0x00])
        var entry = ZIPFixtureEntry.deflated(path: "ds4/template.json", compressedData: rawDeflate, uncompressedData: Data("Foundry rules".utf8))
        entry.declaredSizes = (UInt32(rawDeflate.count), claimed)
        let archive = try FoundryZIPArchive(data: makeZIP(entries: [entry]))

        #expect(throws: FoundryImportError.self) {
            _ = try archive.data(forPath: "ds4/template.json")
        }
    }

    @Test("A link in a selected folder that points outside is neither listed nor read")
    func symbolicLinkInFolder() throws {
        let base = URL.temporaryDirectory.appending(path: "Foundry-\(UUID().uuidString)")
        let root = base.appending(path: "package")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let secret = base.appending(path: "secret.json")
        try Data("secret".utf8).write(to: secret)
        try Data("{}".utf8).write(to: root.appending(path: "system.json"))
        try FileManager.default.createSymbolicLink(at: root.appending(path: "link.json"), withDestinationURL: secret)
        try FileManager.default.createSymbolicLink(at: root.appending(path: "outside"), withDestinationURL: base)

        let source = try FoundryVTTDataSource(url: root, limits: .default)

        #expect(source.paths == ["system.json"])
        #expect(try source.data(forPath: "link.json") == nil)
        #expect(try source.data(forPath: "outside/secret.json") == nil)
    }

    @Test("A file of a folder swapped for a link after the listing is not followed out")
    func fileReplacedByLink() throws {
        let base = URL.temporaryDirectory.appending(path: "Foundry-\(UUID().uuidString)")
        let root = base.appending(path: "package")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let secret = base.appending(path: "secret.json")
        try Data("secret".utf8).write(to: secret)
        let listed = root.appending(path: "system.json")
        try Data("{}".utf8).write(to: listed)
        let source = try FoundryVTTDataSource(url: root, limits: .default)

        try FileManager.default.removeItem(at: listed)
        try FileManager.default.createSymbolicLink(at: listed, withDestinationURL: secret)

        #expect(throws: FoundryImportError.self) {
            _ = try source.data(forPath: "system.json")
        }
    }

    @Test("Checks CRC-32 before returning entry data")
    func verifiesChecksum() throws {
        let archiveData = makeZIP(entries: [
            .stored(path: "ds4/system.json", data: Data("{}".utf8), checksumOverride: 0)
        ])
        let archive = try FoundryZIPArchive(data: archiveData)

        #expect(throws: FoundryImportError.self) {
            _ = try archive.data(forPath: "ds4/system.json")
        }
    }
}

private struct ZIPFixtureEntry {
    let path: String
    let flags: UInt16
    var method: UInt16
    let compressedData: Data
    let uncompressedData: Data
    let checksum: UInt32
    var versionMadeBy: UInt16 = 20
    var externalAttributes: UInt32 = 0
    var extra = Data()
    /// Compressed and uncompressed size as the headers claim them, when they lie.
    var declaredSizes: (UInt32, UInt32)?
    /// The path of the local header, when it differs from the directory's.
    var localPath: String?

    var sizes: (UInt32, UInt32) { declaredSizes ?? (UInt32(compressedData.count), UInt32(uncompressedData.count)) }

    static func stored(
        path: String,
        data: Data,
        flags: UInt16 = 0x0800,
        checksumOverride: UInt32? = nil
    ) -> Self {
        Self(
            path: path,
            flags: flags,
            method: 0,
            compressedData: data,
            uncompressedData: data,
            checksum: checksumOverride ?? crc32(of: data)
        )
    }

    static func deflated(path: String, compressedData: Data, uncompressedData: Data) -> Self {
        Self(
            path: path,
            flags: 0x0800,
            method: 8,
            compressedData: compressedData,
            uncompressedData: uncompressedData,
            checksum: crc32(of: uncompressedData)
        )
    }
}

private func makeZIP(entries: [ZIPFixtureEntry], declaredEntryCount: UInt16? = nil) -> Data {
    var localRecords = Data()
    var centralDirectory = Data()

    for entry in entries {
        let pathData = Data(entry.path.utf8)
        let localPathData = Data((entry.localPath ?? entry.path).utf8)
        let localOffset = UInt32(localRecords.count)

        localRecords.appendLittleEndian(UInt32(0x0403_4B50))
        localRecords.appendLittleEndian(UInt16(20))
        localRecords.appendLittleEndian(entry.flags)
        localRecords.appendLittleEndian(entry.method)
        localRecords.appendLittleEndian(UInt16(0))
        localRecords.appendLittleEndian(UInt16(0))
        localRecords.appendLittleEndian(entry.checksum)
        localRecords.appendLittleEndian(entry.sizes.0)
        localRecords.appendLittleEndian(entry.sizes.1)
        localRecords.appendLittleEndian(UInt16(localPathData.count))
        localRecords.appendLittleEndian(UInt16(entry.extra.count))
        localRecords.append(localPathData)
        localRecords.append(entry.extra)
        localRecords.append(entry.compressedData)

        centralDirectory.appendLittleEndian(UInt32(0x0201_4B50))
        centralDirectory.appendLittleEndian(entry.versionMadeBy)
        centralDirectory.appendLittleEndian(UInt16(20))
        centralDirectory.appendLittleEndian(entry.flags)
        centralDirectory.appendLittleEndian(entry.method)
        centralDirectory.appendLittleEndian(UInt16(0))
        centralDirectory.appendLittleEndian(UInt16(0))
        centralDirectory.appendLittleEndian(entry.checksum)
        centralDirectory.appendLittleEndian(entry.sizes.0)
        centralDirectory.appendLittleEndian(entry.sizes.1)
        centralDirectory.appendLittleEndian(UInt16(pathData.count))
        centralDirectory.appendLittleEndian(UInt16(entry.extra.count))
        centralDirectory.appendLittleEndian(UInt16(0))
        centralDirectory.appendLittleEndian(UInt16(0))
        centralDirectory.appendLittleEndian(UInt16(0))
        centralDirectory.appendLittleEndian(entry.externalAttributes)
        centralDirectory.appendLittleEndian(localOffset)
        centralDirectory.append(pathData)
        centralDirectory.append(entry.extra)
    }

    var archive = localRecords
    let centralDirectoryOffset = UInt32(archive.count)
    archive.append(centralDirectory)
    archive.appendLittleEndian(UInt32(0x0605_4B50))
    archive.appendLittleEndian(UInt16(0))
    archive.appendLittleEndian(UInt16(0))
    archive.appendLittleEndian(declaredEntryCount ?? UInt16(entries.count))
    archive.appendLittleEndian(declaredEntryCount ?? UInt16(entries.count))
    archive.appendLittleEndian(UInt32(centralDirectory.count))
    archive.appendLittleEndian(centralDirectoryOffset)
    archive.appendLittleEndian(UInt16(0))
    return archive
}

private func crc32(of data: Data) -> UInt32 {
    var checksum = UInt32.max
    for byte in data {
        checksum ^= UInt32(byte)
        for _ in 0..<8 {
            let mask = UInt32(bitPattern: -Int32(checksum & 1))
            checksum = checksum >> 1 ^ (0xEDB8_8320 & mask)
        }
    }
    return checksum ^ UInt32.max
}

private extension Data {
    mutating func appendLittleEndian(_ value: UInt16) {
        append(UInt8(truncatingIfNeeded: value))
        append(UInt8(truncatingIfNeeded: value >> 8))
    }

    mutating func appendLittleEndian(_ value: UInt32) {
        append(UInt8(truncatingIfNeeded: value))
        append(UInt8(truncatingIfNeeded: value >> 8))
        append(UInt8(truncatingIfNeeded: value >> 16))
        append(UInt8(truncatingIfNeeded: value >> 24))
    }
}

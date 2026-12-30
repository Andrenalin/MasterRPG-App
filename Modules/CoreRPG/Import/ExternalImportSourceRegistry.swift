// @copyright André Trettin

import Foundation

/// Actor-isolated registry which separates source identity from mutable file bytes.
///
/// A stable scope follows a renamed file through its resource identifier, survives an atomic file
/// replacement through its path alias, and avoids silently merging copied worlds or arbitrary VTTs.
/// First-time scopes are deterministic from intrinsic, semantic, or content identity so separate
/// devices converge before their indexes synchronize; an explicit copied-source choice remains new.
public actor ExternalImportSourceRegistry {
    public static let shared = ExternalImportSourceRegistry()

    public init(directoryUrl: URL? = nil) {
        self.explicitDirectoryUrl = directoryUrl
    }

    public func resolve(
        _ descriptor: ExternalImportSourceDescriptor,
        fallbackEntries: [ExternalImportSourceEntry] = []
    ) async throws -> ExternalImportSourceResolution {
        let storedEntries = try await load()
        let entries = Self.merging(storedEntries, with: fallbackEntries)
        let aliases = Self.aliases(for: descriptor.sourceUrl)
        return Self.resolve(descriptor, among: entries, aliases: aliases)
    }

    /// Atomically revalidates the reviewed identity and reserves it before domain mutation starts.
    ///
    /// Unlike `resolve`, this method mutates the registry. Call it only from the serialized commit
    /// path. A failed domain transaction can safely leave the reservation behind: its purpose is to
    /// ensure all later reviews derive IDs from the same canonical source scope.
    public func claim(
        _ intent: ExternalImportSourceClaimIntent,
        descriptor: ExternalImportSourceDescriptor,
        fallbackEntries: [ExternalImportSourceEntry] = [],
        claimedAt: Date = .now
    ) async throws -> ExternalImportSourceClaimResult {
        let aliases = Self.aliases(for: descriptor.sourceUrl)
        let newCopyScopeId: UUID = switch intent {
        case .selectedNew(let scopeId): scopeId
        case .resolved, .selectedExisting: UUID()
        }
        let destination = indexUrl
        return try await FileManager.default.updateFile(coordinatingAccessTo: destination) { coordinatedUrl in
            let storedEntries = try Self.decodeEntriesIfPresent(at: coordinatedUrl)
            let resolutionEntries = Self.merging(storedEntries, with: fallbackEntries)
            let latestResolution = Self.resolve(
                descriptor,
                among: resolutionEntries,
                aliases: aliases,
                newCopyScopeId: newCopyScopeId
            )

            let result = Self.revalidate(
                intent,
                latestResolution: latestResolution,
                descriptor: descriptor,
                entries: resolutionEntries,
                aliases: aliases
            )
            guard case .claimed(let scopeId) = result else { return result }

            let updatedEntries = Self.registering(
                scopeId: scopeId,
                descriptor: descriptor,
                aliases: aliases,
                importedAt: claimedAt,
                in: storedEntries
            )
            try Self.write(updatedEntries, to: coordinatedUrl)
            return result
        }
    }

    /// Registers a newly chosen scope or refreshes the aliases of an existing one.
    public func register(
        scopeId: UUID,
        descriptor: ExternalImportSourceDescriptor,
        importedAt: Date = .now
    ) async throws {
        let aliases = Self.aliases(for: descriptor.sourceUrl)
        let destination = indexUrl
        try await FileManager.default.updateFile(coordinatingAccessTo: destination) { coordinatedUrl in
            let entries = try Self.decodeEntriesIfPresent(at: coordinatedUrl)
            let updatedEntries = Self.registering(
                scopeId: scopeId,
                descriptor: descriptor,
                aliases: aliases,
                importedAt: importedAt,
                in: entries
            )
            try Self.write(updatedEntries, to: coordinatedUrl)
        }
    }

    public func allEntries() async throws -> [ExternalImportSourceEntry] {
        try await load()
    }

    private static let currentFormatVersion = 2
    private let explicitDirectoryUrl: URL?

    /// Resolved on every use (not captured at init), so the shared registry follows the iCloud
    /// root after an identity change. See CODE_AUDIT_19 §3.8.
    private var directoryUrl: URL {
        explicitDirectoryUrl ?? FileManager.preferredRootUrl
            .appending(path: CloudDocumentController.documentDirName)
            .appending(path: "foundry")
            .appending(path: "sources", directoryHint: .isDirectory)
    }
}

// Internal, not private: the source matching lives in ExternalImportSourceRegistry+Matching.swift.
extension ExternalImportSourceRegistry {
    struct Index: Codable, Sendable {
        let formatVersion: Int
        let entries: [ExternalImportSourceEntry]
    }

    struct IndexVersion: Decodable, Sendable {
        let formatVersion: Int
    }

    struct SourceAliases: Sendable {
        let file: String?
        let volume: String?
        let path: String
    }

    var indexUrl: URL {
        directoryUrl.appending(path: "sources.json")
    }

    func load() async throws -> [ExternalImportSourceEntry] {
        let status = try await FileManager.default.fileExists(coordinatingAccessAt: indexUrl)
        guard status.exists, !status.isDirectory else { return [] }
        let data = try await FileManager.default.contentsOfFile(coordinatingAccessAt: indexUrl)
        do {
            return try Self.decodeEntries(from: data)
        } catch is DecodingError {
            // Moved aside under write coordination, read again there.
            return try await FileManager.default.updateFile(coordinatingAccessTo: indexUrl) { url in
                try Self.decodeEntriesIfPresent(at: url)
            }
        }
    }

    /// An index that cannot be read (cut off, damaged) is moved aside and a new one is started: it only says which
    /// source an import came from, and kept it would make every later import fail.
    static func decodeEntriesIfPresent(at url: URL) throws -> [ExternalImportSourceEntry] {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return [] }
        do {
            return try decodeEntries(from: Data(contentsOf: url))
        } catch is DecodingError {
            let damaged = url.deletingPathExtension().appendingPathExtension("damaged.json")
            try? FileManager.default.removeItem(at: damaged)
            try FileManager.default.moveItem(at: url, to: damaged)
            return []
        }
    }

    static func decodeEntries(from data: Data) throws -> [ExternalImportSourceEntry] {
        // The version first: a newer index may look damaged to this one, and must be kept.
        let version = try JSONCoding.iso8601Decoder.decode(IndexVersion.self, from: data).formatVersion
        guard (1...Self.currentFormatVersion).contains(version) else {
            throw ExternalImportSourceRegistryError.unsupportedIndexVersion(version)
        }
        return try JSONCoding.iso8601Decoder.decode(Index.self, from: data).entries
    }

    static func encodedIndex(_ entries: [ExternalImportSourceEntry]) throws -> Data {
        try JSONCoding.iso8601SortedKeysEncoder.encode(Index(formatVersion: Self.currentFormatVersion, entries: entries))
    }

    static func merging(
        _ storedEntries: [ExternalImportSourceEntry],
        with fallbackEntries: [ExternalImportSourceEntry]
    ) -> [ExternalImportSourceEntry] {
        var byScope: [UUID: ExternalImportSourceEntry] = [:]
        for entry in fallbackEntries {
            guard let existing = byScope[entry.scopeId] else {
                byScope[entry.scopeId] = entry
                continue
            }
            if entry.lastImportedAt > existing.lastImportedAt {
                byScope[entry.scopeId] = entry
            }
        }

        // The local registry retains physical aliases which an archive intentionally omits. Prefer
        // its newest entry for a scope even when a synced archive has a later import timestamp.
        var storedByScope: [UUID: ExternalImportSourceEntry] = [:]
        for entry in storedEntries {
            guard let existing = storedByScope[entry.scopeId] else {
                storedByScope[entry.scopeId] = entry
                continue
            }
            if entry.lastImportedAt > existing.lastImportedAt {
                storedByScope[entry.scopeId] = entry
            }
        }
        for (scopeId, entry) in storedByScope {
            byScope[scopeId] = entry
        }
        return Array(byScope.values)
    }
}

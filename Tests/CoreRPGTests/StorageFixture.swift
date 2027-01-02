// @copyright André Trettin

import Foundation

@testable import CoreRPG

/// An App Group and an iCloud Drive container of a test's own, as plain temporary folders, and a
/// defaults suite for the list of files to copy.
struct StorageFixture: Sendable {
    let folder: URL
    let appGroup: URL
    let iCloud: URL
    let defaultsSuite: String

    init() throws {
        folder = URL.temporaryDirectory.appending(path: "Storage-\(UUID().uuidString)", directoryHint: .isDirectory)
        appGroup = folder.appending(path: "AppGroup", directoryHint: .isDirectory)
        iCloud = folder.appending(path: "iCloud", directoryHint: .isDirectory)
        defaultsSuite = "StorageFixture-\(UUID().uuidString)"
        try FileManager.default.createDirectory(at: appGroup, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: iCloud, withIntermediateDirectories: true)
    }

    var roots: FileStorageRoots {
        FileStorageRoots(appGroup: appGroup, iCloud: iCloud)
    }

    func store() -> AppGroupFileStore {
        let roots = roots
        return AppGroupFileStore(roots: { roots }, defaultsSuite: defaultsSuite)
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults().removePersistentDomain(forName: defaultsSuite)
    }

    /// Writes `text` to `path` below `container`.
    @discardableResult
    func write(_ text: String, to path: String, in container: URL) throws -> URL {
        let url = container.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    func text(of path: String, in container: URL) -> String? {
        (try? Data(contentsOf: container.appending(path: path))).map { String(decoding: $0, as: UTF8.self) }
    }

    /// Every file below `container` with its content, hidden ones included.
    func files(in container: URL) -> [String: String] {
        guard let enumerator = FileManager.default.enumerator(at: container, includingPropertiesForKeys: [.isRegularFileKey]) else { return [:] }
        var files: [String: String] = [:]
        while let url = enumerator.nextObject() as? URL {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  let data = try? Data(contentsOf: url) else { continue }
            let path = url.pathComponents.suffix(enumerator.level).joined(separator: "/")
            files[path] = String(decoding: data, as: UTF8.self)
        }
        return files
    }
}

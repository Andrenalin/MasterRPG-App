// @copyright André Trettin

import Foundation
import os.log

/// The item files of the local database in the App Group container.
///
/// Earlier versions kept them in the iCloud Drive folder whatever the database setting was. A
/// one-time migration copies the files the local database references, under the same folder and
/// file names. Nothing in iCloud Drive is changed or deleted, and no file in the App Group is
/// replaced.
///
/// The referenced files are listed once and the list shrinks as they arrive. A file that cannot
/// be copied yet (iCloud cannot deliver it) stays listed for the next launch. Once the list is
/// empty the migration is over for good.
public actor AppGroupFileStore {
    public static let shared = AppGroupFileStore()

    private let roots: @Sendable () -> FileStorageRoots
    private let record: FileMigrationRecord
    private var migrationTask: Task<Void, Never>?

    init(
        roots: @escaping @Sendable () -> FileStorageRoots = { .current },
        defaultsSuite: String = UserDefaults.appGroupString
    ) {
        self.roots = roots
        record = FileMigrationRecord(suiteName: defaultsSuite)
    }

    /// Runs what is left of the migration. A call during a running one waits for it.
    ///
    /// - Parameter referencedPaths: The paths below `Documents` of the files the local database
    ///   references, or `nil` when it cannot be read. Asked only until it was answered once.
    public func migrate(referencing referencedPaths: @escaping @Sendable () async -> [String]?) async {
        if let migrationTask {
            await migrationTask.value
            return
        }
        let roots = roots
        let record = record
        let task = Task(priority: .utility) {
            await Self.migrate(roots: roots(), record: record, referencedPaths: referencedPaths)
        }
        migrationTask = task
        await task.value
        migrationTask = nil
    }

    /// Deletes every item file in the App Group, for Reset Data. The databases, the bookmarks and
    /// iCloud Drive stay. The migration is over too: nothing references a file any more.
    public func removeAllFiles() async {
        migrationTask?.cancel()
        await migrationTask?.value
        record.remaining = []
        guard let appGroup = roots().appGroup else { return }
        let documents = appGroup.appending(path: CloudDocumentController.documentDirName)
        guard FileManager.default.fileExists(atPath: documents.path(percentEncoded: false)) else { return }
        do {
            try await FileManager.default.updateFile(coordinatingAccessTo: documents) { folder in
                let names = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
                for name in names {
                    try FileManager.default.removeItem(at: folder.appending(path: name))
                }
            }
        } catch {
            Logger.fileStore.error("Cannot delete the local files: \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
        }
    }

    /// The names still to be copied into `folder` (a path below `Documents`). A new file must not
    /// take one of them: the copy would be skipped and the older item would show the new file.
    static func pendingFileNames(in folder: String, defaultsSuite: String = UserDefaults.appGroupString) -> Set<String> {
        let folderComponents = folder.split(separator: "/").map(String.init)
        let paths = FileMigrationRecord(suiteName: defaultsSuite).remaining ?? []
        return Set(paths.compactMap { path in
            let components = path.split(separator: "/").map(String.init)
            guard let name = components.last, Array(components.dropLast()) == folderComponents else { return nil }
            return name
        })
    }

    @concurrent
    private static func migrate(
        roots: FileStorageRoots,
        record: FileMigrationRecord,
        referencedPaths: @Sendable () async -> [String]?
    ) async {
        // Without iCloud Drive (signed out, or not set up yet) nothing is recorded, so a later
        // launch tries again.
        guard record.remaining?.isEmpty != true, let iCloud = roots.iCloud, let appGroup = roots.appGroup else { return }
        let source = iCloud.appending(path: CloudDocumentController.documentDirName)
        let destination = appGroup.appending(path: CloudDocumentController.documentDirName)

        var remaining: [String]
        if let listed = record.remaining {
            remaining = listed
        } else {
            guard let referenced = await referencedPaths() else { return }
            remaining = Set(referenced).filter { !exists($0, below: destination) }.sorted()
            record.remaining = remaining
            Logger.fileStore.notice("File migration: \(referenced.count, privacy: .public) files referenced, \(remaining.count, privacy: .public) to copy from iCloud Drive")
        }

        for path in remaining {
            guard !Task.isCancelled else { return }
            if !exists(path, below: destination) {
                do {
                    // Coordinated, so a file that is not downloaded is fetched first.
                    try await FileManager.default.copyItemWithoutReplacing(
                        coordinatingAccessFrom: source.appending(path: path),
                        to: destination.appending(path: path)
                    )
                } catch {
                    // A file someone else wrote since the check is there all the same. Decided
                    // by what is on disk: a folder that cannot be made reports "file exists" too.
                    if !exists(path, below: destination) {
                        Logger.fileStore.error("Cannot copy \(path, privacy: .private) from iCloud Drive: \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
                        continue
                    }
                }
            }
            guard !Task.isCancelled else { return }
            remaining.removeAll { $0 == path }
            record.remaining = remaining
        }
    }

    private static func exists(_ path: String, below root: URL) -> Bool {
        FileManager.default.fileExists(atPath: root.appending(path: path).path(percentEncoded: false))
    }
}

/// The state of the migration, in the shared defaults.
private struct FileMigrationRecord: Sendable {
    let suiteName: String
    private static let key = "MasterRPGFileMigration"

    /// The paths still to copy: `nil` until the database was read, empty once the migration is over.
    var remaining: [String]? {
        get { UserDefaults(suiteName: suiteName)?.stringArray(forKey: Self.key) }
        nonmutating set { UserDefaults(suiteName: suiteName)?.set(newValue, forKey: Self.key) }
    }
}

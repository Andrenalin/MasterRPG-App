// @copyright André Trettin

import Foundation
import Synchronization

/// Where the app keeps its item files. It follows the database setting: the local database keeps
/// them in the App Group container, where the share extension reaches them too, and the iCloud
/// database keeps them in the app's iCloud Drive folder.
public enum FileStorageMode: Sendable, Equatable {
    case appGroup
    case iCloud

    public init(useCloudKit: Bool) {
        self = useCloudKit ? .iCloud : .appGroup
    }
}

/// The containers item files can live in. Injectable, so the rules can be tested on plain folders.
public struct FileStorageRoots: Sendable {
    let appGroup: URL?
    let iCloud: URL?

    init(appGroup: URL?, iCloud: URL?) {
        self.appGroup = appGroup
        self.iCloud = iCloud
    }

    static var current: FileStorageRoots {
        FileStorageRoots(appGroup: FileManager.groupURL, iCloud: FileManager.cloudURL)
    }

    /// The container files are stored in. Without iCloud Drive the iCloud database falls back to
    /// the App Group, and without an App Group both fall back to the documents directory rather
    /// than failing (an entitlement mismatch, see CODE_AUDIT §5.1, §9.3).
    func rootUrl(for mode: FileStorageMode) -> URL {
        switch mode {
        case .iCloud: iCloud ?? appGroup ?? URL.documentsDirectory
        case .appGroup: appGroup ?? URL.documentsDirectory
        }
    }

    /// Whether `url` lies among the files of the database that is not in use. A bookmark that
    /// resolves there is ignored, so the local database never reads or deletes an iCloud Drive
    /// file and the iCloud database never touches a local one.
    func belongsToOtherStorage(_ url: URL, mode: FileStorageMode) -> Bool {
        let otherRoot: URL? = switch mode {
        case .appGroup: iCloud
        // Without iCloud Drive the App Group is the iCloud database's own storage.
        case .iCloud: iCloud == nil ? nil : appGroup?.appending(path: CloudDocumentController.documentDirName)
        }
        guard let otherRoot else { return false }
        let path = CloudDocumentController.canonicalPath(url)
        return path.hasPrefix(CloudDocumentController.canonicalPath(otherRoot) + "/")
    }
}

/// The storage mode of this process.
public enum FileStorage {
    private static let loadedMode = Mutex<FileStorageMode?>(nil)

    /// The mode of the loaded database, or the stored setting before one is loaded.
    public static var mode: FileStorageMode {
        loadedMode.withLock { $0 }
            ?? FileStorageMode(useCloudKit: AppSettingsModel.readUseCloudKitFromDefaults())
    }

    /// Ties the file storage to the database this process loads. Changing the setting quits the
    /// app, and until then the files must stay with the database that is still open.
    public static func use(_ mode: FileStorageMode) {
        loadedMode.withLock { $0 = mode }
    }
}

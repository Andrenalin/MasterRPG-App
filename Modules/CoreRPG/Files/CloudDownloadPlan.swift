// @copyright André Trettin

import Foundation

/// What happens to the file of an item that links a remote URL.
enum CloudDownloadAction: String, CaseIterable, Identifiable, Sendable {
    /// Downloads the file into the cache of this device. Nothing if it is cached already.
    case download
    /// Saves the file in the module's iCloud folder (downloaded first when it is not cached) and
    /// points the item at it instead of the URL. Cannot be undone.
    case replace
    /// Removes the cached copy; the item keeps its URL. Nothing if the file is not cached.
    case removeCache

    var id: String { rawValue }
}

/// The files of a module's items that are not on this device yet. Every entry has the id of the
/// item it belongs to, which is what the user deselects by.
struct CloudDownloadPlan: Sendable, Equatable {
    struct Entry: Sendable, Equatable, Identifiable {
        let id: UUID
        let name: String
        /// Where the file is: its path below the module folder, or the remote address.
        let detail: String
        /// Whether the file is on this device. Always `false` for an iCloud file, which is only
        /// listed when it is missing; a URL file is listed either way.
        var isOnDevice = false

        /// Whether `action` does anything to this linked remote file. Downloading a cached file
        /// and removing the cache of an uncached one do nothing: such a row is skipped.
        func isEffective(_ action: CloudDownloadAction) -> Bool {
            switch action {
            case .download: !isOnDevice
            case .replace: true
            case .removeCache: isOnDevice
            }
        }
    }

    /// Items whose file is in the module's iCloud folder but not downloaded on this device.
    var cloudFiles: [Entry] = []
    /// Items that link a remote file (`FileLocation.url`), cached on this device or not. The
    /// uncached ones can be downloaded; all of them can be replaced with a file in iCloud.
    var urlFiles: [Entry] = []

    /// The linked remote files that are not in the cache yet.
    var uncachedUrlFiles: [Entry] { urlFiles.filter { !$0.isOnDevice } }

    var isEmpty: Bool { cloudFiles.isEmpty && urlFiles.isEmpty }

    /// The ids of every entry the user can select.
    var selectableIds: [UUID] { cloudFiles.map(\.id) + urlFiles.map(\.id) }

    /// The plan without what the user deselected.
    func restricted(toDeselected deselected: Set<UUID>) -> CloudDownloadPlan {
        var result = self
        result.cloudFiles.removeAll { deselected.contains($0.id) }
        result.urlFiles.removeAll { deselected.contains($0.id) }
        return result
    }
}

/// One library item as far as the download scan needs it. A value, so the planning needs no model type.
struct CloudDownloadCandidate: Sendable, Equatable {
    let id: UUID
    let name: String
    let location: FileLocation
    /// The path below the module folder for a cloud file, the address for a remote one.
    let detail: String
    /// Whether the file's bytes are on this device. `nil` when that could not be told (no access,
    /// a missing file): such an item is left out, the iCloud sync is what deals with missing files.
    let isOnDevice: Bool?
}

extension CloudDownloadPlan {
    /// The plan for `candidates`: iCloud files that are missing, and every linked remote file, sorted by name. Pure: the result depends only on the arguments.
    static func make(from candidates: [CloudDownloadCandidate]) -> CloudDownloadPlan {
        var plan = CloudDownloadPlan()
        for candidate in candidates {
            guard let isOnDevice = candidate.isOnDevice else { continue }
            let entry = Entry(id: candidate.id, name: candidate.name, detail: candidate.detail, isOnDevice: isOnDevice)
            switch candidate.location {
            case .newCloud where !isOnDevice: plan.cloudFiles.append(entry)
            case .url: plan.urlFiles.append(entry)
            case .newCloud, .appCloud, .icloud, .local, .other: break
            }
        }
        let order: (Entry, Entry) -> Bool = { lhs, rhs in
            let comparison = lhs.name.localizedStandardCompare(rhs.name)
            return comparison == .orderedSame ? lhs.id.uuidString < rhs.id.uuidString : comparison == .orderedAscending
        }
        plan.cloudFiles.sort(by: order)
        plan.urlFiles.sort(by: order)
        return plan
    }
}

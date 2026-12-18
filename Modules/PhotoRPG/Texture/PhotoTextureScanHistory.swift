// @copyright André Trettin

import Foundation

/// The photos earlier texture scans went through, on this device, so a later scan only reads the new ones. A photo is
/// recorded when the person added the textures of a scan, not while it runs: closing the review leaves them for the
/// next scan.
@MainActor
struct PhotoTextureScanHistory {
    /// Bump when the scan finds something it did not before (a new material, a better rule), so photos are read again.
    nonisolated static let revision = 1

    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = "photoTextureScan.photos.v\(PhotoTextureScanHistory.revision)") {
        self.defaults = defaults
        self.key = key
    }

    var photoIds: Set<UUID> {
        Set((defaults.stringArray(forKey: key) ?? []).compactMap(UUID.init(uuidString:)))
    }

    func record(_ ids: some Sequence<UUID>) {
        let all = photoIds.union(ids)
        defaults.set(all.map(\.uuidString).sorted(), forKey: key)
    }

    func reset() {
        defaults.removeObject(forKey: key)
    }
}

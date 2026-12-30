// @copyright André Trettin

#if !os(tvOS)

import Foundation
import Observation

/// The texture scan of the Photo library: reads the photos one after the other, collects the tiles it finds for the
/// person to choose from, and makes Photos of the chosen ones.
@MainActor @Observable
final class PhotoTextureScanModel {
    enum Phase: Equatable {
        case ready
        case scanning
        /// The scan ran through the library or was stopped; the tiles are up for review.
        case finished
        case adding
        case added(count: Int)
    }

    /// The scan stops after this many tiles: a library of hundreds of maps would fill the review with the same stone.
    static let maximumFound = 120

    private(set) var phase: Phase = .ready
    var materials = PhotoTextureMaterial.defaultSelection
    var skipsScannedPhotos = true {
        didSet { refreshPhotoCount() }
    }
    /// The photos a scan would read now. Kept: counting walks the whole library.
    private(set) var photosToScan = 0
    private(set) var photoTotal = 0
    private(set) var photosDone = 0
    /// Photos whose picture was not on this device or could not be read.
    private(set) var unreadablePhotos = 0
    private(set) var found: [PhotoTextureFound] = []
    var selection: Set<UUID> = []
    private(set) var reachedLimit = false

    @ObservationIgnored private let controller: PhotoTextureScanController
    @ObservationIgnored private let history: PhotoTextureScanHistory
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    /// The photos this scan read, recorded in the history when the person adds the tiles.
    @ObservationIgnored private var readPhotoIds: [UUID] = []

    init(controller: PhotoTextureScanController, history: PhotoTextureScanHistory = PhotoTextureScanHistory()) {
        self.controller = controller
        self.history = history
    }

    var isScanning: Bool { phase == .scanning }

    var canStart: Bool {
        (phase == .ready || phase == .finished) && !materials.isEmpty
    }

    var selectedCount: Int { found.count { selection.contains($0.id) } }

    func refreshPhotoCount() {
        photosToScan = scanIds().count
    }

    func start() {
        guard canStart else { return }
        found = []
        selection = []
        readPhotoIds = []
        photosDone = 0
        unreadablePhotos = 0
        reachedLimit = false
        phase = .scanning
        let ids = scanIds()
        photoTotal = ids.count
        scanTask = Task { await run(ids) }
    }

    /// Stops reading photos; what was found stays for the review.
    func stop() {
        scanTask?.cancel()
    }

    func toggle(_ tile: PhotoTextureFound) {
        if selection.contains(tile.id) {
            selection.remove(tile.id)
        } else {
            selection.insert(tile.id)
        }
    }

    func selectAll() {
        selection = Set(found.map(\.id))
    }

    func selectNone() {
        selection = []
    }

    /// Makes Photos of the chosen tiles.
    func add() async {
        guard phase == .finished else { return }
        let chosen = found.filter { selection.contains($0.id) }
        phase = .adding
        let added = await controller.add(chosen)
        // The new photos are textures already; the photos read are not read again unless the person asks. One whose tile
        // could not be written is read again.
        history.record(readPhotoIds.filter { !added.failedSourceIds.contains($0) } + added.photoIds)
        refreshPhotoCount()
        phase = .added(count: added.photoIds.count)
    }

    private func scanIds() -> [UUID] {
        let ids = controller.photoIds()
        guard skipsScannedPhotos else { return ids }
        let seen = history.photoIds
        return ids.filter { !seen.contains($0) }
    }

    private func run(_ ids: [UUID]) async {
        defer {
            // What gave nothing to choose is done with, whether the person adds tiles or not.
            let sources = Set(found.map(\.sourceId))
            history.record(readPhotoIds.filter { !sources.contains($0) })
            scanTask = nil
            phase = .finished
        }
        for id in ids {
            if Task.isCancelled { return }
            if found.count >= Self.maximumFound {
                reachedLimit = true
                return
            }
            if let image = await controller.image(for: id) {
                let hits = await PhotoTextureScanner.scan(image, materials: materials)
                if Task.isCancelled { return }
                readPhotoIds.append(id)
                let name = controller.name(of: id)
                for hit in hits where !isKnown(hit) {
                    let tile = PhotoTextureFound(sourceId: id, sourceName: name, hit: hit)
                    found.append(tile)
                    selection.insert(tile.id)
                }
            } else {
                unreadablePhotos += 1
            }
            photosDone += 1
        }
    }

    /// Whether a tile of the same material that looks the same is among the found ones: maps share their stone.
    private func isKnown(_ hit: PhotoTextureHit) -> Bool {
        found.contains { $0.hit.material == hit.material && $0.hit.signature.isSameTexture(as: hit.signature) }
    }
}

#endif

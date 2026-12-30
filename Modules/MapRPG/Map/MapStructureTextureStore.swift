// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import Observation
import PhotoRPG
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// The state of a texture photo's item: it changes when the photo or its file arrives on this device, so a texture that
/// was not there yet is loaded then, and one that failed is not tried again on every map change.
public struct MapStructureTextureKey: Hashable, Sendable {
    public let photoId: UUID
    let version: Int?
    let fileId: UUID?
    let contentHash: String?
    let hasInlineData: Bool

    init(photoId: UUID, version: Int?) {
        self.photoId = photoId
        self.version = version
        fileId = nil
        contentHash = nil
        hasInlineData = false
    }

    @MainActor
    public init(photoId: UUID, photoRoot: PhotoRootModel) {
        let photo = photoRoot.itemControllable.itemSync(for: photoId) as? PhotoModel
        self.photoId = photoId
        version = photo?.version
        fileId = photo?.fileUrl?.fileId
        contentHash = photo?.fileUrl?.contentHash
        hasInlineData = photo?.fileUrl?.data != nil
    }
}

/// The pictures of the textures of a map's walls, doors and windows, loaded from the Photo library (or the game's
/// photos) once and kept while the map shows them. The 2D layer and the 3D table each hold one.
@MainActor @Observable
public final class MapStructureTextureStore {
    public init() {}

    public private(set) var images: [UUID: CGImage] = [:]
    /// The loads that are running, by photo. A later call waits for the same one instead of skipping the photo.
    @ObservationIgnored private var loading: [UUID: (key: MapStructureTextureKey, task: Task<CGImage?, Never>)] = [:]
    /// The state each photo was last asked for, so that a slower load of an older state does not replace a newer picture.
    @ObservationIgnored private var requestedKeys: [UUID: MapStructureTextureKey] = [:]
    @ObservationIgnored private var failedKeys: [UUID: MapStructureTextureKey] = [:]

    /// The texture photo ids of the entries that have one: the faces of a wall, door, window or piece of furniture, the floor of
    /// a room.
    public static func textureIds(of entries: [MapEntryModel]) -> Set<UUID> {
        Set(entries.filter { $0.isStructure || $0.isRoom }.compactMap(\.textureId))
    }

    /// The keys of the textures `entries` use, to react to a photo that arrives.
    public static func keys(of entries: [MapEntryModel], photoRoot: PhotoRootModel) -> [MapStructureTextureKey] {
        textureIds(of: entries).sorted { $0.uuidString < $1.uuidString }.map { MapStructureTextureKey(photoId: $0, photoRoot: photoRoot) }
    }

    /// Loads what is not loaded yet and drops what `photoIds` no longer holds. A texture whose photo item has not
    /// changed since a failed load is not tried again.
    /// - Returns: whether the pictures changed.
    @discardableResult
    public func load(_ photoIds: Set<UUID>, from photoRoot: PhotoRootModel) async -> Bool {
        await load(
            photoIds,
            key: { MapStructureTextureKey(photoId: $0, photoRoot: photoRoot) },
            picture: { await photoRoot.structureTexture(for: $0) }
        )
    }

    /// `load(_:from:)` with where the pictures come from passed in.
    @discardableResult
    func load(
        _ photoIds: Set<UUID>,
        key makeKey: (UUID) -> MapStructureTextureKey,
        picture: @escaping @MainActor (UUID) async -> CGImage?
    ) async -> Bool {
        var changed = false
        for photoId in images.keys where !photoIds.contains(photoId) {
            images[photoId] = nil
            changed = true
        }
        for photoId in photoIds.sorted(by: { $0.uuidString < $1.uuidString }) where images[photoId] == nil {
            // A texture of the app is drawn here, not loaded from the Photo library.
            if let texture = MapSystemTexture.texture(for: photoId) {
                if let image = MapSystemTexture.image(of: texture) {
                    images[photoId] = image
                    changed = true
                }
                continue
            }
            let key = makeKey(photoId)
            guard failedKeys[photoId] != key else { continue }
            // The load is a task of its own: a caller that is replaced while it waits does not take the picture with it.
            let task: Task<CGImage?, Never>
            if let running = loading[photoId], running.key == key {
                task = running.task
            } else {
                task = Task { await picture(photoId) }
                loading[photoId] = (key, task)
            }
            requestedKeys[photoId] = key
            let image = await task.value
            // A newer state of the photo was asked for meanwhile: this picture is already old.
            guard requestedKeys[photoId] == key else { continue }
            loading[photoId] = nil
            if let image {
                images[photoId] = image
                failedKeys[photoId] = nil
                changed = true
            } else {
                failedKeys[photoId] = key
            }
            // Kept before this check: the next call needs the picture also when this one is no longer wanted.
            guard !Task.isCancelled else { return changed }
        }
        return changed
    }
}

extension PhotoRootModel {
    /// The picture of a texture photo: its thumbnail, which is as large as a wall strip is ever drawn. Downloads the photo
    /// when its file is in the cloud. `nil` while the photo is not on this device.
    @MainActor
    public func structureTexture(for photoId: UUID) async -> CGImage? {
        guard let cache = cacheControllable else { return nil }
        var image = await cache.thumbnail(for: photoId)
        if image == nil, let item = await itemControllable.item(for: photoId) {
            await cache.thumbnailId(for: photoId, item: item, shouldDownload: true)
            image = await cache.thumbnail(for: photoId)
        }
        return image.flatMap(MapStructureTexture.cgImage(from:))
    }
}

extension MapStructureTexture {
    /// The bitmap of a picture, upright.
    public static func cgImage(from image: AKImage) -> CGImage? {
#if canImport(UIKit)
        image.cgImage
#else
        var rect = CGRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
#endif
    }
}

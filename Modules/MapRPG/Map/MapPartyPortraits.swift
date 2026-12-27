// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import PhotoRPG

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The picture of a hero in the party's standard.
public struct PartyPortrait {
    public let image: CGImage
    /// Whether it is the photo's subject on a clear background, which stands as a figure. Else it is the whole photo.
    public let isCutout: Bool

    public init(image: CGImage, isCutout: Bool) {
        self.image = image
        self.isCutout = isCutout
    }
}

/// The state of a hero's photo item. A photo a player has not received yet is missing or has no file, so its arrival changes
/// this value and the portrait is loaded again.
public struct PartyPhotoState: Equatable, Sendable {
    let photoId: UUID
    let version: Int?
    let fileId: UUID?
    let contentHash: String?
    let hasInlineData: Bool
}

extension MapRootModel {
    public func partyPhotoState(photoId: UUID) -> PartyPhotoState {
        let photo = photoRoot.itemControllable.itemSync(for: photoId) as? PhotoModel
        return PartyPhotoState(
            photoId: photoId,
            version: photo?.version,
            fileId: photo?.fileUrl?.fileId,
            contentHash: photo?.fileUrl?.contentHash,
            hasInlineData: photo?.fileUrl?.data != nil
        )
    }

    /// The portraits of the heroes' photos, by photo. A photo that cannot be loaded has none.
    public func partyPortraits(of heroes: [PartyHero]) async -> [UUID: PartyPortrait] {
        var portraits: [UUID: PartyPortrait] = [:]
        for photoId in Set(heroes.compactMap(\.photoId)) {
            guard !Task.isCancelled else { break }
            portraits[photoId] = await partyPortrait(photoId: photoId)
        }
        return portraits
    }

    private func partyPortrait(photoId: UUID) async -> PartyPortrait? {
        guard let cache = photoRoot.cacheControllable else { return nil }
        let item = await photoRoot.itemControllable.item(for: photoId)
        if let item, let cutout = await photoRoot.pinCutout(for: photoId, item: item) {
            return PartyPortrait(image: cutout, isCutout: true)
        }
        var thumbnail = await cache.thumbnail(for: photoId)
        if thumbnail == nil, let item {
            await cache.thumbnailId(for: photoId, item: item, shouldDownload: true)
            thumbnail = await cache.thumbnail(for: photoId)
        }
#if os(macOS)
        let image = thumbnail?.cgImage(forProposedRect: nil, context: nil, hints: nil)
#else
        let image = thumbnail?.cgImage
#endif
        return image.map { PartyPortrait(image: $0, isCutout: false) }
    }
}

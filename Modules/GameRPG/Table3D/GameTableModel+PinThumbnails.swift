// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import CoreRPG
import Foundation
import MapRPG
import PhotoRPG
import RealityKit
import SwiftUI
import os.log

#if os(visionOS)
import DiceRPG
import TabletopKit
#endif

/// A failed pin photo load: the photo and the state of its item at that time. The item of a photo
/// a player has not received yet is missing or has no file, so a later arrival changes this value
/// and allows a retry, while an unchanged one is not retried on every map sync.
struct PinPhotoLoadAttempt: Equatable {
    let photoId: UUID
    let version: Int?
    let fileId: UUID?
    let contentHash: String?
    let hasInlineData: Bool
}

extension GameTableModel {
    // MARK: - Pin Thumbnails & Menu

    /// The current state of the photo item behind a pin's photo (game copy first, like `item(for:)`).
    func pinPhotoLoadAttempt(photoId: UUID) -> PinPhotoLoadAttempt {
        let photo = photoRoot.itemControllable.itemSync(for: photoId) as? PhotoModel
        return PinPhotoLoadAttempt(
            photoId: photoId,
            version: photo?.version,
            fileId: photo?.fileUrl?.fileId,
            contentHash: photo?.fileUrl?.contentHash,
            hasInlineData: photo?.fileUrl?.data != nil
        )
    }

    /// Records a failed load and re-syncs the pins as soon as the photo item changes, so a photo
    /// that reaches a player after the pin appeared is shown without leaving the 3D table.
    /// - Parameter attempt: the state of the photo before the load: a file that arrived while it loaded is a change.
    private func markPinPhotoFailed(pinId: UUID, photoId: UUID, attempt: PinPhotoLoadAttempt) {
        failedPinPhotos[pinId] = attempt
        pinPhotoRetryTasks[pinId]?.cancel()
        pinPhotoRetryTasks[pinId] = Task { [weak self] in
            guard let changes = self?.photoItemChanges(photoId: photoId) else { return }
            for await current in changes where current != attempt {
                guard !Task.isCancelled else { return }
                self?.syncPawnsWithMapPins()
                return
            }
        }
    }

    private func photoItemChanges(photoId: UUID) -> some AsyncSequence<PinPhotoLoadAttempt, Never> {
        Observations { [weak self] in
            self?.pinPhotoLoadAttempt(photoId: photoId)
                ?? PinPhotoLoadAttempt(photoId: photoId, version: nil, fileId: nil, contentHash: nil, hasInlineData: false)
        }
    }

    /// Loads the pin's photo thumbnail (2D pin pipeline) onto the 3D token.
    func loadPinThumbnail(pinId: UUID, photoId: UUID, token: UUID) async {
        defer {
            // Only the load that is still current for this pin may clear its bookkeeping: a newer
            // load has already replaced `pendingPinPhotoIds[pinId]`, `pendingPinLoadTokens[pinId]` and
            // `pendingThumbnailTasks[pinId]`, and must keep them. The token names the load itself;
            // matching on the photo id alone let a cancelled load of photo X clear the bookkeeping of
            // a newer load of the same photo X. See CODE_AUDIT_26 §3.5.
            if pendingPinLoadTokens[pinId] == token {
                pendingPinLoadTokens[pinId] = nil
                pendingPinPhotoIds[pinId] = nil
                pendingThumbnailTasks[pinId] = nil
            }
        }
        guard !Task.isCancelled, let cache = photoRoot.cacheControllable else { return }
        let attempt = pinPhotoLoadAttempt(photoId: photoId)
        var image = await cache.thumbnail(for: photoId)
        if image == nil {
            if let item = await photoRoot.itemControllable.item(for: photoId) {
                await cache.thumbnailId(for: photoId, item: item, shouldDownload: true)
                image = await cache.thumbnail(for: photoId)
            }
        }
        guard !Task.isCancelled else { return }
        let currentPin = currentMapModel().flatMap { mapModel in
            pinId == mapModel.pointer.id
                ? mapModel.pointer
                : mapModel.mapPins.first(where: { $0.id == pinId })
        }
        guard currentPin?.photoId == photoId,
              let pawn = setup.pinPawns.first(where: { $0.pinId == pinId }) else { return }
        guard let image else {
            // Don't retry on every map sync: wait until the pin's photo changes.
            markPinPhotoFailed(pinId: pinId, photoId: photoId, attempt: attempt)
            return
        }
        guard pawn.setPhotoTexture(image) else {
            // The texture could not be made from this thumbnail; retry only when the photo changes.
            markPinPhotoFailed(pinId: pinId, photoId: photoId, attempt: attempt)
            return
        }
        failedPinPhotos[pinId] = nil
        pinPhotoRetryTasks[pinId]?.cancel()
        pinPhotoRetryTasks[pinId] = nil
        pawn.loadedPhotoId = photoId
        await standUpPinSubject(pinId: pinId, photoId: photoId)
    }

    /// Second load stage: stands the photo's subject on the token. Without a usable subject (or
    /// when it cannot be made) the flat photo disc from the first stage stays, which is final
    /// for this photo version, so no retry bookkeeping.
    private func standUpPinSubject(pinId: UUID, photoId: UUID) async {
        guard !Task.isCancelled,
              let item = await photoRoot.itemControllable.item(for: photoId),
              let cutout = await photoRoot.pinCutout(for: photoId, item: item),
              !Task.isCancelled else { return }
        let currentPhotoId = currentMapModel().flatMap { mapModel in
            pinId == mapModel.pointer.id
                ? mapModel.pointer.photoId
                : mapModel.mapPins.first(where: { $0.id == pinId })?.photoId
        }
        guard currentPhotoId == photoId,
              let pawn = setup.pinPawns.first(where: { $0.pinId == pinId }),
              pawn.loadedPhotoId == photoId else { return }
        // An open popover on this pin moves up above the figure that now stands on it.
        if pawn.setStandee(cutout) {
            updateAttachmentPositions()
        }
    }

    /// Starts the bookkeeping of a thumbnail load and returns the token that load must present to
    /// `loadPinThumbnail`, or `nil` when the pin is already loading this photo or it failed unchanged.
    func beginPinPhotoLoad(pinId: UUID, photoId: UUID) -> UUID? {
        guard pendingPinPhotoIds[pinId] != photoId,
              failedPinPhotos[pinId] != pinPhotoLoadAttempt(photoId: photoId) else { return nil }
        let token = UUID()
        pendingPinPhotoIds[pinId] = photoId
        pendingPinLoadTokens[pinId] = token
        return token
    }

    /// Records the thumbnail-load `Task` spawned for `pinId`, cancelling any
    /// still-running load for that same pin it supersedes.
    func trackThumbnailTask(for pinId: UUID, _ task: Task<Void?, Never>) {
        pendingThumbnailTasks[pinId]?.cancel()
        pendingThumbnailTasks[pinId] = task
    }

    /// The master moves every pin. A player moves its own pin and the player pins the game
    /// master gave this device (`MapPinModel.isControlled(by:)`, observers included), and may
    /// move the shared pointer while the game master has made that pointer visible, matching
    /// the existing 2D game-map contract.
    func canMovePin(_ pinId: UUID) -> Bool {
        guard let mapModel = currentMapModel() else { return false }
        // The editor's table moves pins like the game master does; the pointer is a game's.
        if isPreview { return pinId != mapModel.pointer.id }
        if pinId == mapModel.pointer.id {
            return isGameMaster || mapModel.pointer.isShown
        }
        return isGameMaster
            || mapModel.mapPins.first(where: { $0.id == pinId })?.isControlled(by: playerPinId) == true
    }
}

#endif

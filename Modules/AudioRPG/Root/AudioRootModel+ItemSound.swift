// @copyright André Trettin

import CoreRPG
import Foundation
import os.log

/// Item sounds outside the playlist, for other modules: a weather loops its ambient sound while
/// it is animated and plays its lightning sound for each strike a tap starts. They play on this
/// device only; in a game every device plays them itself, from the Audio that came with the
/// weather.
public extension AudioRootModel {
    /// Loops the Audio `itemId` for `ownerId` (for example one weather viewer), in place of what
    /// the owner looped before. Owners of the same Audio share one player.
    func startLoopingSound(itemId: UUID, ownerId: UUID) async {
        await itemSoundController.startLoop(itemId: itemId, ownerId: ownerId)
    }

    /// Stops what `ownerId` loops, unless another owner still loops the same Audio.
    func stopLoopingSound(ownerId: UUID) {
        itemSoundController.stopLoop(ownerId: ownerId)
    }

    /// Plays the Audio `itemId` once, beside the music and other sounds.
    func playSoundOnce(itemId: UUID) async {
        await itemSoundController.playOnce(itemId: itemId)
    }
}

extension ItemController {
    /// The bytes of the audio item's file, from the library or the running game.
    func soundData(for itemId: UUID) async -> Data? {
        guard let fileUrlDataController,
              let fileUrl = await item(for: itemId)?.fileUrl else {
            Logger.audioController.debug("ItemController: Sound \(itemId, privacy: .public) has no file here")
            return nil
        }
        do {
            // Mapped: a long ambient file is not copied into memory, and a sound played again is not read again.
            return try await fileUrlDataController.loadData(for: fileUrl, options: .mappedIfSafe)
        } catch {
            Logger.audioController.error("ItemController: Cannot read sound \(itemId, privacy: .public): \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
            return nil
        }
    }
}

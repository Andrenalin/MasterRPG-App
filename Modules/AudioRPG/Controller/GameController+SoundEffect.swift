// @copyright André Trettin

import CoreRPG
import Foundation
import os.log

// MARK: - Sound effects

extension GameController {
    func isSoundEffect(id itemId: UUID) async -> Bool {
        guard await !isPlaylist(id: itemId) else { return false }
        return GameSoundEffect.fits(byteCount: await fileByteCount(for: itemId))
    }

    @discardableResult
    @MainActor func playSoundEffect(id itemId: UUID) async -> Bool {
        guard let data = await soundEffectData(for: itemId) else {
            Logger.audioController.debug("GameController: Sound effect \(itemId, privacy: .public) not played — its file is not here or too large")
            return false
        }
        return soundEffectController.play(data: data)
    }

    /// The bytes of the item's file, read only when it is small enough to be a sound effect.
    private func soundEffectData(for itemId: UUID) async -> Data? {
        guard let fileUrlDataController = itemController.fileUrlDataController,
              let fileUrl = await itemController.item(for: itemId)?.fileUrl,
              GameSoundEffect.fits(byteCount: await fileUrlDataController.byteCount(of: fileUrl))
        else { return nil }
        do {
            return try await fileUrlDataController.loadData(for: fileUrl)
        } catch {
            Logger.audioController.error("GameController: Cannot read sound effect \(itemId, privacy: .public): \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
            return nil
        }
    }
}

// @copyright André Trettin

import AudioRPG
import CoreRPG
import SwiftUI

public extension WeatherRootModel {
    /// Plays the weather's lightning sound once, if it has one. Called for a strike a tap started
    /// here, and on a player's device for the game master's strike.
    func playLightningSound(of model: WeatherModel) {
        guard let audioId = model.lightningAudioId else { return }
        Task { await audioRoot.playSoundOnce(itemId: audioId) }
    }

    /// Loops `audioId` until the calling task is cancelled, then stops it. Each call is an owner
    /// of its own, so a cancelled call that ends late never stops the call that replaced it.
    func loopAmbientSound(_ audioId: UUID) async {
        let ownerId = UUID()
        await audioRoot.startLoopingSound(itemId: audioId, ownerId: ownerId)
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(3600))
        }
        audioRoot.stopLoopingSound(ownerId: ownerId)
    }
}

public extension View {
    /// Loops the ambient sound `audioId` while this view is on screen, `nil` for silence.
    func weatherAmbientSound(root: WeatherRootModel, audioId: UUID?) -> some View {
        task(id: audioId) {
            guard let audioId else { return }
            await root.loopAmbientSound(audioId)
        }
    }
}

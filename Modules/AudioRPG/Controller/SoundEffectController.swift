// @copyright André Trettin

import CoreRPG
import AVFoundation
import Foundation
import os.log

/// Plays the game's sound effects: short audio tracks that start at once, in players of their
/// own, like the dice sound. They are not part of the playlist and not coordinated through
/// SharePlay, so the music neither waits for them nor stops.
///
/// Effects may overlap. The players that still play are kept (a released `AVAudioPlayer` stops);
/// the finished ones are dropped at the next play, and the oldest one stops when too many play.
@MainActor
final class SoundEffectController {
    static let maximumConcurrentEffects = 4

    private var players: [AVAudioPlayer] = []

    /// The number of effects that are kept playing.
    var activeEffectCount: Int { players.count }

    /// Plays `data` at the sound effect volume. Returns `false` for data that is too large to be
    /// a sound effect or that is no playable audio.
    @discardableResult
    func play(data: Data) -> Bool {
        guard GameSoundEffect.fits(byteCount: data.count) else {
            Logger.audioController.debug("SoundEffectController: \(data.count, privacy: .public) bytes are no sound effect")
            return false
        }
        let player: AVAudioPlayer
        do {
            player = try AVAudioPlayer(data: data)
        } catch {
            Logger.audioController.error("SoundEffectController: Cannot play the sound effect: \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
            return false
        }
        player.volume = GameSoundEffect.volume
        players.removeAll { !$0.isPlaying }
        while players.count >= Self.maximumConcurrentEffects {
            players.removeFirst().stop()
        }
        guard player.play() else {
            Logger.audioController.error("SoundEffectController: The sound effect did not start")
            return false
        }
        players.append(player)
        return true
    }

    func stopAll() {
        players.forEach { $0.stop() }
        players.removeAll()
    }
}

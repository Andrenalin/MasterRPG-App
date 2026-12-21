// @copyright André Trettin

import CoreRPG
import Foundation
import os.log
import AudioRPG

// MARK: - Sound effects

extension MasterController {
    /// Plays a sound effect for everyone: an audio track small enough (`GameSoundEffect`) to play
    /// at once on every device, in its own player and unsynchronized with the music.
    ///
    /// Play and forget: unlike `requestAudioPlay(_:)` nothing waits for the players. When every
    /// player reported the file, only the item id goes out. Otherwise the message carries the
    /// audio's package; a player that lacked it imports it, plays it and answers with the normal
    /// receipt, so the next effect goes out as an id only. See `GameNetworkModel.isSoundEffect`.
    func sendSoundEffect(_ reference: NetworkCodableDataType) async {
        let audio = root.audioRoot.audioGameControllable
        guard !asProxy,
              reference.type == .audio,
              await audio.isSoundEffect(id: reference.id)
        else {
            Logger.networking.debug("MasterController: Sound effect \(reference.id, privacy: .public) ignored — not an audio small enough to be a sound effect")
            return
        }

        _ = await audio.playSoundEffect(id: reference.id)

        let payload = await soundEffectPayload(for: reference)
        Logger.networking.info("MasterController: Sound effect \(reference.id, privacy: .public) sent with \(payload.data?.count ?? 0, privacy: .public) package bytes")
        await send(type: .update, subtype: .generic, updated: payload)
    }

    /// The id alone when every player has the file, the audio's package when one lacks it. A
    /// package that cannot be built, or whose message would take more than
    /// `GameSoundEffect.maximumChunkCount` SharePlay chunks with this game's envelope, still
    /// sends the id: the players that have the file hear it.
    private func soundEffectPayload(for reference: NetworkCodableDataType) async -> NetworkCodableDataType {
        let audio = root.audioRoot.audioGameControllable
        guard !audio.missingPlayers(ofItem: reference.id).isEmpty else { return reference }
        let package: NetworkCodableDataType
        do {
            package = try await audioPackage(for: reference.id)
        } catch {
            Logger.networking.error("MasterController: Sound effect \(reference.id, privacy: .public) goes out without its package: \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
            return reference
        }
        let payloadByteCount = package.data?.count ?? 0
        let envelopeByteCount = soundEffectEnvelopeByteCount(for: reference)
        guard GameSoundEffect.fitsChunks(payloadByteCount: payloadByteCount, envelopeByteCount: envelopeByteCount) else {
            Logger.networking.warning("MasterController: Sound effect \(reference.id, privacy: .public) goes out without its package: \(payloadByteCount, privacy: .public) bytes beside a \(envelopeByteCount, privacy: .public)-byte envelope take more than \(GameSoundEffect.maximumChunkCount, privacy: .public) chunks")
            return reference
        }
        return package
    }

    /// The encoded size of this game's sound effect envelope without data: the sender and the
    /// master state with the roster, which grows with the players and their companions.
    func soundEffectEnvelopeByteCount(for reference: NetworkCodableDataType) -> Int {
        let envelope = root.gameModel.outgoingMessage(
            counter: Int.max,
            type: .update,
            subType: .generic,
            asMaster: true,
            data: reference
        )
        return envelope.encodeData()?.count ?? GameSoundEffect.maximumMessageByteCount
    }
}

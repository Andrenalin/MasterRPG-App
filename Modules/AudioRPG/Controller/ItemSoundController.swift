// @copyright André Trettin

import CoreRPG
import AVFoundation
import Foundation
import os.log

/// Plays the files of audio items in players of their own, outside the playlist and not
/// coordinated through SharePlay: looping sounds, such as a weather's ambient sound, and sounds
/// played once, such as its lightning sound. Both play at the sound effect volume beside the
/// music and do not pause it.
///
/// A looping sound is started for an owner, such as one weather viewer. Owners that ask for the
/// same item share one player, which stops when the last of them stops.
@MainActor
final class ItemSoundController {
    /// The most sounds played once that are kept playing at the same time.
    static let maximumConcurrentSounds = 4

    /// Reads the bytes of an item's file, `nil` when it has none or it cannot be read.
    typealias DataLoader = @MainActor (UUID) async -> Data?

    private let loadData: DataLoader
    /// The looping players, by item id.
    private var loops: [UUID: AVAudioPlayer] = [:]
    /// The item each owner wants to loop.
    private var loopOwners: [UUID: UUID] = [:]
    /// The items whose looping player is being loaded.
    private var loadingLoops: Set<UUID> = []
    /// The sounds played once that may still play: a released `AVAudioPlayer` stops.
    private var sounds: [AVAudioPlayer] = []

    init(loadData: @escaping DataLoader) {
        self.loadData = loadData
        observeAudioSession()
    }

    /// A call or an alarm stops the players, and a reset of the media server leaves them dead: nothing else starts a loop
    /// again while its owner stays on screen. macOS has no interruptions.
    private func observeAudioSession() {
#if !os(macOS)
        Task { [weak self] in
            for await note in NotificationCenter.default.notifications(named: AVAudioSession.interruptionNotification) {
                guard let self else { return }
                let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
                let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
                if type == .ended, AVAudioSession.InterruptionOptions(rawValue: options ?? 0).contains(.shouldResume) {
                    resumeLoops()
                }
            }
        }
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: AVAudioSession.mediaServicesWereResetNotification) {
                guard let self else { return }
                await rebuildLoops()
            }
        }
#endif
    }

    /// The items that loop now.
    var loopingItemIds: Set<UUID> { Set(loops.keys) }

    /// The number of sounds played once that are kept.
    var activeSoundCount: Int { sounds.count }

    /// Loops `itemId` for `ownerId`, in place of what the owner looped before. An item another
    /// owner loops already is not started a second time.
    func startLoop(itemId: UUID, ownerId: UUID) async {
        guard loopOwners[ownerId] != itemId else { return }
        stopLoop(ownerId: ownerId)
        loopOwners[ownerId] = itemId
        await loadLoop(itemId: itemId)
    }

    private func loadLoop(itemId: UUID) async {
        guard loops[itemId] == nil, !loadingLoops.contains(itemId) else { return }

        loadingLoops.insert(itemId)
        let data = await loadData(itemId)
        await Self.prepareAudioSession()
        loadingLoops.remove(itemId)

        // Every owner may have stopped while the file loaded.
        guard isWanted(itemId), loops[itemId] == nil else { return }
        guard let data, let player = Self.player(for: data, itemId: itemId) else { return }
        player.numberOfLoops = -1
        guard player.play() else {
            Logger.audioController.error("ItemSoundController: The looping sound \(itemId, privacy: .public) did not start")
            return
        }
        loops[itemId] = player
    }

    /// Stops the owner's looping sound, unless another owner still loops the same item.
    func stopLoop(ownerId: UUID) {
        guard let itemId = loopOwners.removeValue(forKey: ownerId), !isWanted(itemId) else { return }
        loops.removeValue(forKey: itemId)?.stop()
    }

    /// Plays the loops that were stopped from outside.
    func resumeLoops() {
        for (itemId, player) in loops where !player.isPlaying && !player.play() {
            Logger.audioController.error("ItemSoundController: The looping sound \(itemId, privacy: .public) did not start again")
        }
    }

    /// Makes new players for the loops the owners want.
    func rebuildLoops() async {
        loops.values.forEach { $0.stop() }
        loops.removeAll()
        for itemId in Set(loopOwners.values) {
            await loadLoop(itemId: itemId)
        }
    }

    /// Plays `itemId` once. Sounds may overlap; the oldest stops when too many play. Returns
    /// whether it started.
    @discardableResult
    func playOnce(itemId: UUID) async -> Bool {
        guard let data = await loadData(itemId) else { return false }
        await Self.prepareAudioSession()
        guard let player = Self.player(for: data, itemId: itemId) else { return false }
        sounds.removeAll { !$0.isPlaying }
        while sounds.count >= Self.maximumConcurrentSounds {
            sounds.removeFirst().stop()
        }
        guard player.play() else {
            Logger.audioController.error("ItemSoundController: The sound \(itemId, privacy: .public) did not start")
            return false
        }
        sounds.append(player)
        return true
    }

    /// A sound played before the music or a game set up the audio session would go by the default category, which the
    /// ring switch silences and which stops the music of other apps. Blocking calls, so not on the main actor.
    @concurrent
    private static func prepareAudioSession() async {
#if !os(macOS)
        let session = AVAudioSession.sharedInstance()
        guard session.category != .playback else { return }
        do {
            // As `AudioPlayerSession` sets it up for the playlist.
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
        } catch {
            Logger.audioController.error("ItemSoundController: Cannot set the audio session category: \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
        }
#endif
    }

    private func isWanted(_ itemId: UUID) -> Bool {
        loopOwners.values.contains(itemId)
    }

    private static func player(for data: Data, itemId: UUID) -> AVAudioPlayer? {
        do {
            let player = try AVAudioPlayer(data: data)
            player.volume = GameSoundEffect.volume
            return player
        } catch {
            Logger.audioController.error("ItemSoundController: Cannot play the sound \(itemId, privacy: .public): \(error.logIdentifier, privacy: .public) \(error.localizedDescription, privacy: .private)")
            return nil
        }
    }
}

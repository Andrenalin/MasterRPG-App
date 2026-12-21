// @copyright André Trettin

#if canImport(Testing)
import AVFoundation
import Foundation
import Testing

@testable import AdventureRPG
@testable import AudioRPG
@testable import CoreRPG
@testable import GameRPG

/// The game master's sound effect: a short audio track that plays at once on every device,
/// unsynchronized with the music, without a wire change. See `GameNetworkModel.isSoundEffect`
/// and `MasterController.sendSoundEffect(_:)`.
@Suite("Sound effects", .serialized)
@MainActor
struct SoundEffectTests {
    // MARK: - Shape

    private func message(
        _ type: RPGMessageType,
        _ subType: RPGMessageActionType,
        module: NetworkModules = .audio,
        bytes: Int? = nil,
        from role: GameType = .master
    ) -> GameNetworkModel {
        GameNetworkModel(
            counter: 1,
            proxyCounter: 0,
            type: type,
            subType: subType,
            masterId: UUID(),
            sender: GameSenderModel(id: UUID(), role: role, name: "Sender", characterId: nil),
            data: NetworkCodableDataType(
                id: UUID(), type: module, version: 3,
                data: bytes.map { Data(count: $0) },
                assetVersion: 5
            )
        )
    }

    @Test("Only the game master's .update/.generic audio is a sound effect, and it is never a Journal asset")
    func shape() {
        let reference = message(.update, .generic)
        let package = message(.update, .generic, bytes: 90_000)
        #expect(reference.isSoundEffect)
        #expect(package.isSoundEffect)
        #expect(!reference.carriesAsset)
        #expect(!package.carriesAsset)

        // Near misses.
        #expect(!message(.update, .generic, from: .player).isSoundEffect, "a player's shared audio")
        #expect(message(.update, .generic, bytes: 90_000, from: .player).carriesAsset, "a player's shared audio stays an asset")
        #expect(!message(.update, .playAudio).isSoundEffect)
        #expect(!message(.store, .generic).isSoundEffect)
        #expect(!message(.update, .generic, module: .photo).isSoundEffect)
    }

    @Test("SharePlay keeps no sound effect for a later send or a retry")
    func noRetryOrDeferral() {
        #expect(!RPGSharePlayController.retainsUndeliveredMessage(message(.update, .generic, bytes: 90_000)))
        #expect(!RPGSharePlayController.retainsUndeliveredMessage(message(.update, .generic)))
        #expect(RPGSharePlayController.retainsUndeliveredMessage(message(.update, .playAudio)))
        #expect(RPGSharePlayController.retainsUndeliveredMessage(message(.update, .generic, bytes: 90_000, from: .player)))
    }

    @Test("A sound effect travels in the current wire version, with and without its package")
    func wireFormatIsUnchanged() throws {
        for bytes in [nil, 90_000] {
            let effect = message(.update, .generic, bytes: bytes)
            let decoded = try #require(GameNetworkModel.decodeData(of: effect.encodeData()))
            #expect(decoded.version == GameNetworkModel.currentVersion)
            #expect(decoded.isSoundEffect)
            #expect(decoded.data.data?.count == bytes)
        }
    }

    @Test("A sound effect file is at most 400,000 bytes: nine chunks with a typical envelope")
    func sizeLimit() {
        #expect(GameSoundEffect.chunkByteCount == SharePlaySingleQueuePackageSender.packageSize)
        #expect(GameSoundEffect.maximumMessageByteCount == 576_000)
        #expect(GameSoundEffect.maximumByteCount == 400_000)
        #expect(GameSoundEffect.envelopeReserve == 40_000)
        #expect(GameSoundEffect.fits(byteCount: 400_000))
        #expect(!GameSoundEffect.fits(byteCount: 400_001))
        #expect(!GameSoundEffect.fits(byteCount: 0))
        #expect(!GameSoundEffect.fits(byteCount: nil))
    }

    @Test("The chunk check counts the payload in Base64 beside the envelope")
    func chunkCheck() {
        // 420,000 bytes are 560,000 in Base64.
        #expect(GameSoundEffect.fitsChunks(payloadByteCount: 420_000, envelopeByteCount: 16_000))
        #expect(!GameSoundEffect.fitsChunks(payloadByteCount: 420_000, envelopeByteCount: 16_001))
        #expect(!GameSoundEffect.fitsChunks(payloadByteCount: 420_001, envelopeByteCount: 16_000))
    }

    // MARK: - Message flow

    /// A short track in the game master's library, small enough to be a sound effect, with real
    /// audio so it also plays.
    private static func soundEffectId(in root: GameRoot) async throws -> UUID {
        let id = UUID()
        let url = try SoundEffectTestAudio.write()
        let fileUrl = FileUrl(fileId: id, url: url, location: .local, module: NetworkModules.audio.token, relativeUrl: nil)
        root.audioRoot.itemController.replace(model: AudioModel(id: id, name: "Door Creak", fileUrl: fileUrl), isInsert: true)
        try #require(await root.audioRoot.gameController.isSoundEffect(id: id))
        return id
    }

    /// Every player reports the file, in a second report (the first one used counter 1).
    private static func reportEveryone(in env: MultiConnectionTestEnvironment, audioId: UUID) async throws {
        for root in [env.player1Root, env.player2Root, env.player3Root] {
            let report = MultiConnectionAudioTests.audioReport(from: root, availableIds: [audioId], counter: 2)
            _ = try await env.master.handleAudio(report)
        }
        #expect(env.masterRoot.audioRoot.gameController.missingPlayers(ofItem: audioId).isEmpty)
    }

    private static func sentMessages(in env: MultiConnectionTestEnvironment, after baseline: Int) -> [GameNetworkModel] {
        env.masterNetworkSpy.sendResponseHistory
            .dropFirst(baseline)
            .compactMap { $0 as? GameNetworkModel }
    }

    @Test("The game master sends the package while a player lacks the file, the id once all have it")
    func masterSendsPackageOnlyWhenNeeded() async throws {
        let env = try await MultiConnectionAudioTests.preparedEnvironment()
        let audioId = try await Self.soundEffectId(in: env.masterRoot)
        let reference = await env.masterRoot.audioRoot.gameController.share(id: audioId)

        // Player 2 lacks it: the package goes out with the play command.
        try await MultiConnectionAudioTests.reportAvailability(
            in: env, audioId: audioId,
            availablePlayerIds: [env.player1Config.id, env.player3Config.id]
        )
        var baseline = env.masterNetworkSpy.sendResponseHistory.count
        await env.master.game(message: reference, actionType: .generic)
        let withPackage = try #require(Self.sentMessages(in: env, after: baseline).last)
        #expect(withPackage.isSoundEffect)
        #expect(withPackage.targetId == nil)
        #expect(withPackage.data.id == audioId)
        #expect(withPackage.data.data != nil)
        #expect(!withPackage.carriesAsset)
        // Play and forget: nothing waits for the players.
        #expect(env.master.gameModel.pendingAudioPlays.isEmpty)

        // Everybody has it: only the id.
        try await Self.reportEveryone(in: env, audioId: audioId)
        baseline = env.masterNetworkSpy.sendResponseHistory.count
        await env.master.game(message: reference, actionType: .generic)
        let idOnly = try #require(Self.sentMessages(in: env, after: baseline).last)
        #expect(idOnly.isSoundEffect)
        #expect(idOnly.data.id == audioId)
        #expect(idOnly.data.data == nil)
        #expect(env.master.gameModel.pendingAudioPlays.isEmpty)
    }

    /// A track of exactly `GameSoundEffect.maximumByteCount` bytes in the game master's library.
    private static func largestSoundEffectId(in root: GameRoot) async throws -> UUID {
        let id = UUID()
        let url = URL.temporaryDirectory.appending(path: "effect-\(id.uuidString).m4a")
        try Data((0..<GameSoundEffect.maximumByteCount).map { _ in UInt8.random(in: 0...255) }).write(to: url)
        let fileUrl = FileUrl(fileId: id, url: url, location: .local, module: NetworkModules.audio.token, relativeUrl: nil)
        root.audioRoot.itemController.replace(model: AudioModel(id: id, name: "Thunder", fileUrl: fileUrl), isInsert: true)
        try #require(await root.audioRoot.gameController.isSoundEffect(id: id))
        return id
    }

    @Test("The largest sound effect takes exactly nine SharePlay chunks")
    func largestEffectTakesNineChunks() async throws {
        let env = try await MultiConnectionAudioTests.preparedEnvironment()
        let audioId = try await Self.largestSoundEffectId(in: env.masterRoot)
        let reference = await env.masterRoot.audioRoot.gameController.share(id: audioId)
        try await MultiConnectionAudioTests.reportAvailability(in: env, audioId: audioId, availablePlayerIds: [])

        let baseline = env.masterNetworkSpy.sendResponseHistory.count
        await env.master.game(message: reference, actionType: .generic)
        let sent = try #require(Self.sentMessages(in: env, after: baseline).last)
        let payload = try #require(sent.data.data)
        let encoded = try #require(await RPGSharePlayController.encodedData(for: sent))
        let sender = SharePlaySingleQueuePackageSender { (_: PackageMessage) in }
        #expect(sender.packageCount(for: encoded) == GameSoundEffect.maximumChunkCount)
        #expect(encoded.count <= GameSoundEffect.maximumMessageByteCount)
        // The master's estimate matches the real encoding.
        #expect(GameSoundEffect.fitsChunks(
            payloadByteCount: payload.count,
            envelopeByteCount: env.master.soundEffectEnvelopeByteCount(for: reference)
        ))
    }

    @Test("With a roster too large for nine chunks, the id goes out without the package")
    func largeRosterSendsIdOnly() async throws {
        let env = try await MultiConnectionAudioTests.preparedEnvironment()
        let audioId = try await Self.largestSoundEffectId(in: env.masterRoot)
        let reference = await env.masterRoot.audioRoot.gameController.share(id: audioId)
        try await MultiConnectionAudioTests.reportAvailability(in: env, audioId: audioId, availablePlayerIds: [])
        let longName = String(repeating: "N", count: GameSenderModel.maxNameLength)
        let extraPlayers = (0..<400).map { _ in
            PlayerGameModel(id: UUID(), type: .player, name: longName, characterId: UUID(), supporterTier: .none, companions: [])
        }
        env.masterRoot.gameModel.gameRoster = GameRosterModel(players: env.masterRoot.gameModel.gameRoster.players + extraPlayers)
        #expect(env.master.soundEffectEnvelopeByteCount(for: reference) > GameSoundEffect.envelopeReserve)

        let baseline = env.masterNetworkSpy.sendResponseHistory.count
        await env.master.game(message: reference, actionType: .generic)
        let sent = try #require(Self.sentMessages(in: env, after: baseline).last)
        #expect(sent.isSoundEffect)
        #expect(sent.data.id == audioId)
        #expect(sent.data.data == nil)
    }

    @Test("The game master sends nothing for an audio that is no sound effect")
    func masterRefusesNonEffects() async throws {
        let env = try await MultiConnectionAudioTests.preparedEnvironment()
        let unknown = NetworkCodableDataType(id: UUID(), type: .audio, version: 0)
        let baseline = env.masterNetworkSpy.sendResponseHistory.count
        await env.master.game(message: unknown, actionType: .generic)
        #expect(Self.sentMessages(in: env, after: baseline).isEmpty)

        // One byte over the limit, and a playlist.
        let tooLargeId = UUID()
        let url = URL.temporaryDirectory.appending(path: "effect-\(tooLargeId.uuidString).m4a")
        try Data(count: GameSoundEffect.maximumByteCount + 1).write(to: url)
        let fileUrl = FileUrl(fileId: tooLargeId, url: url, location: .local, module: NetworkModules.audio.token, relativeUrl: nil)
        let audio = env.masterRoot.audioRoot
        audio.itemController.replace(model: AudioModel(id: tooLargeId, name: "Long", fileUrl: fileUrl), isInsert: true)
        let effectId = try await Self.soundEffectId(in: env.masterRoot)
        let playlistId = UUID()
        audio.itemController.replace(
            model: AudioModel(id: playlistId, name: "Playlist", entries: [AudioEntryModel(id: UUID(), audioId: effectId)]),
            isInsert: true
        )
        for id in [tooLargeId, playlistId] {
            #expect(await !audio.gameController.isSoundEffect(id: id))
            let reference = await audio.gameController.share(id: id)
            let before = env.masterNetworkSpy.sendResponseHistory.count
            await env.master.game(message: reference, actionType: .generic)
            #expect(Self.sentMessages(in: env, after: before).isEmpty, "audio \(id) is too large or a playlist")
        }
    }

    @Test("A player keeps a received package and answers with the normal receipt; an id alone is not answered")
    func playerReceivesSoundEffect() async throws {
        let env = try await MultiConnectionAudioTests.preparedEnvironment()
        env.player2Root.adventureRoot.startGame()
        let audioId = try await Self.soundEffectId(in: env.masterRoot)
        let reference = await env.masterRoot.audioRoot.gameController.share(id: audioId)
        try await MultiConnectionAudioTests.reportAvailability(in: env, audioId: audioId, availablePlayerIds: [])

        var baseline = env.masterNetworkSpy.sendResponseHistory.count
        await env.master.game(message: reference, actionType: .generic)
        let withPackage = try #require(Self.sentMessages(in: env, after: baseline).last)

        // A player that lacked the file keeps it and reports it.
        let playerAudio = env.player2Root.audioRoot.gameControllable
        #expect(await !playerAudio.hasItem(id: audioId, version: withPackage.data.version))
        let receipt = try #require(try await env.player2.handleAudio(withPackage))
        #expect(receipt.subType == .ok)
        #expect(receipt.data.id == audioId)
        #expect(receipt.data.data == nil)
        #expect(await playerAudio.hasItem(id: audioId, version: withPackage.data.version))
        #expect(await playerAudio.hasLocalFileData(for: audioId))
        // ... and played it.
        #expect(env.player2Root.audioRoot.gameController.soundEffectController.activeEffectCount == 1)

        // The receipt makes the next effect an id only.
        _ = try await env.master.handleAudio(receipt)
        #expect(!env.masterRoot.audioRoot.gameController.missingPlayers(ofItem: audioId).contains(env.player2Config.id))

        // The id alone plays the file that is here and is not answered.
        try await Self.reportEveryone(in: env, audioId: audioId)
        baseline = env.masterNetworkSpy.sendResponseHistory.count
        await env.master.game(message: reference, actionType: .generic)
        let idOnly = try #require(Self.sentMessages(in: env, after: baseline).last)
        #expect(idOnly.data.data == nil)
        #expect(try await env.player2.handleAudio(idOnly) == nil)

        // A player without the file is not answered either: it does not ask for it.
        #expect(try await env.player3.handleAudio(idOnly) == nil)
    }

    @Test("A sound effect that arrives through the player's SharePlay receive pipeline plays")
    func playerPlaysSoundEffectFromSharePlay() async throws {
        let env = try await MultiConnectionAudioTests.preparedEnvironment()
        let audioId = try await Self.soundEffectId(in: env.masterRoot)
        let reference = await env.masterRoot.audioRoot.gameController.share(id: audioId)
        try await MultiConnectionAudioTests.reportAvailability(in: env, audioId: audioId, availablePlayerIds: [])

        let baseline = env.masterNetworkSpy.sendResponseHistory.count
        await env.master.game(message: reference, actionType: .generic)
        let sent = try #require(Self.sentMessages(in: env, after: baseline).last)
        #expect(sent.data.data != nil)
        // As SharePlay delivers it: encoded, chunked and decoded again.
        let onTheWire = try #require(GameNetworkModel.decodeData(of: sent.encodeData()))

        let player = env.player2Root.audioRoot.gameController
        #expect(player.soundEffectController.activeEffectCount == 0)
        await env.player2.receivedSharePlay(onTheWire, participantId: UUID())
        #expect(await env.player2Root.audioRoot.audioGameControllable.hasLocalFileData(for: audioId))
        #expect(player.soundEffectController.activeEffectCount == 1)
    }

    @Test("A sound effect from a player, or one on the game master's own device, is ignored")
    func playerIgnoresForeignOrOwnEffects() async throws {
        let env = try await MultiConnectionAudioTests.preparedEnvironment()
        let audioId = try await Self.soundEffectId(in: env.masterRoot)
        let reference = await env.masterRoot.audioRoot.gameController.share(id: audioId)
        try await MultiConnectionAudioTests.reportAvailability(in: env, audioId: audioId, availablePlayerIds: [])
        let baseline = env.masterNetworkSpy.sendResponseHistory.count
        await env.master.game(message: reference, actionType: .generic)
        let withPackage = try #require(Self.sentMessages(in: env, after: baseline).last)

        // The same shape from a player is a shared audio for the game master, not an effect.
        let forged = env.player1Root.gameModel.outgoingMessage(
            counter: 7,
            type: .update,
            subType: .generic,
            asMaster: false,
            data: withPackage.data
        )
        #expect(try await env.player2.handleAudio(forged) == nil)

        // The game master's own device played it when it sent it.
        env.player3.gameModel.asGameMaster = true
        #expect(try await env.player3.handleAudio(withPackage) == nil)
        #expect(await !env.player3Root.audioRoot.gameControllable.hasItem(id: audioId, version: withPackage.data.version))
    }
}

/// A real, tiny audio file: a tenth of a second of silence as AAC.
enum SoundEffectTestAudio {
    static func write() throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "effect-\(UUID().uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1
        ]
        do {
            let file = try AVAudioFile(forWriting: url, settings: settings)
            let frames: AVAudioFrameCount = 4_410
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames))
            buffer.frameLength = frames
            try file.write(from: buffer)
        }
        return url
    }
}
#endif

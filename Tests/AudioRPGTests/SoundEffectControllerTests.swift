// @copyright André Trettin

#if canImport(Testing)
import AVFoundation
import Foundation
import Testing

@testable import AudioRPG
@testable import CoreRPG

/// The player of the game's sound effects, beside the playlist. See `SoundEffectController`.
@Suite("Sound effect controller")
@MainActor
struct SoundEffectControllerTests {
    @Test("Data that is too large or no audio does not play")
    func refusesUnplayableData() {
        let controller = SoundEffectController()
        #expect(!controller.play(data: Data(count: GameSoundEffect.maximumByteCount + 1)))
        #expect(!controller.play(data: Data()))
        #expect(!controller.play(data: Data("no audio".utf8)))
        #expect(controller.activeEffectCount == 0)
    }

    @Test("A short track plays beside others, and at most four are kept")
    func playsAndBoundsConcurrentEffects() throws {
        let data = try Self.shortAudio()
        #expect(GameSoundEffect.fits(byteCount: data.count))
        let controller = SoundEffectController()
        for _ in 0..<(SoundEffectController.maximumConcurrentEffects + 2) {
            #expect(controller.play(data: data))
        }
        #expect(controller.activeEffectCount <= SoundEffectController.maximumConcurrentEffects)
        controller.stopAll()
        #expect(controller.activeEffectCount == 0)
    }

    /// A tenth of a second of silence as AAC.
    private static func shortAudio() throws -> Data {
        let url = URL.temporaryDirectory.appending(path: "effect-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1]
        do {
            let file = try AVAudioFile(forWriting: url, settings: settings)
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4_410))
            buffer.frameLength = 4_410
            try file.write(from: buffer)
        }
        return try Data(contentsOf: url)
    }

    @Test("The sound effect volume is the dice sound's")
    func volume() {
        #expect(GameSoundEffect.volume == 0.33)
    }
}
#endif

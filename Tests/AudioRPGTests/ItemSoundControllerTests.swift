// @copyright André Trettin

#if canImport(Testing)
import AVFoundation
import Foundation
import Testing

@testable import AudioRPG
@testable import CoreRPG

/// Item sounds outside the playlist: a weather's looping ambient sound and its lightning sound.
/// See `ItemSoundController`.
@Suite("Item sound controller")
@MainActor
struct ItemSoundControllerTests {
    @Test("Owners of the same Audio share one loop, which stops with the last owner")
    func ownersShareOneLoop() async throws {
        let data = try Self.shortAudio()
        let audioId = UUID()
        let first = UUID()
        let second = UUID()
        let loads = LoadCounter()
        let controller = ItemSoundController { _ in
            loads.count += 1
            return data
        }

        await controller.startLoop(itemId: audioId, ownerId: first)
        await controller.startLoop(itemId: audioId, ownerId: second)
        #expect(controller.loopingItemIds == [audioId])
        #expect(loads.count == 1, "the second owner reuses the running loop")

        controller.stopLoop(ownerId: first)
        #expect(controller.loopingItemIds == [audioId])
        controller.stopLoop(ownerId: second)
        #expect(controller.loopingItemIds.isEmpty)
    }

    @Test("An owner that asks for another Audio stops its old loop")
    func ownerSwitchesLoop() async throws {
        let data = try Self.shortAudio()
        let owner = UUID()
        let oldId = UUID()
        let newId = UUID()
        let controller = ItemSoundController { _ in data }

        await controller.startLoop(itemId: oldId, ownerId: owner)
        await controller.startLoop(itemId: newId, ownerId: owner)
        #expect(controller.loopingItemIds == [newId])
        controller.stopAll()
        #expect(controller.loopingItemIds.isEmpty)
    }

    @Test("After a media reset the wanted loops get new players")
    func rebuildsLoops() async throws {
        let data = try Self.shortAudio()
        let audioId = UUID()
        let loads = LoadCounter()
        let controller = ItemSoundController { _ in
            loads.count += 1
            return data
        }
        await controller.startLoop(itemId: audioId, ownerId: UUID())

        await controller.rebuildLoops()

        #expect(controller.loopingItemIds == [audioId])
        #expect(loads.count == 2)
        controller.stopAll()
    }

    @Test("A loop whose owner stopped while its file loaded never starts")
    func stoppedWhileLoading() async throws {
        let data = try Self.shortAudio()
        let owner = UUID()
        let gate = LoadGate()
        let controller = ItemSoundController { _ in
            await gate.wait()
            return data
        }

        let start = Task { await controller.startLoop(itemId: UUID(), ownerId: owner) }
        await gate.waitUntilEntered()
        controller.stopLoop(ownerId: owner)
        gate.open()
        await start.value
        #expect(controller.loopingItemIds.isEmpty)
    }

    @Test("Missing or unplayable data plays nothing")
    func unplayableData() async {
        let controller = ItemSoundController { _ in Data("no audio".utf8) }
        await controller.startLoop(itemId: UUID(), ownerId: UUID())
        #expect(controller.loopingItemIds.isEmpty)
        #expect(await !controller.playOnce(itemId: UUID()))

        let empty = ItemSoundController { _ in nil }
        #expect(await !empty.playOnce(itemId: UUID()))
    }

    @Test("Sounds played once overlap, and at most four are kept")
    func playOnceBoundsConcurrentSounds() async throws {
        let data = try Self.shortAudio()
        let controller = ItemSoundController { _ in data }
        for _ in 0..<(ItemSoundController.maximumConcurrentSounds + 2) {
            #expect(await controller.playOnce(itemId: UUID()))
        }
        #expect(controller.activeSoundCount <= ItemSoundController.maximumConcurrentSounds)
        controller.stopAll()
        #expect(controller.activeSoundCount == 0)
    }

    @MainActor
    private final class LoadCounter {
        var count = 0
    }

    /// Holds a load until the test opens it.
    @MainActor
    private final class LoadGate {
        private var isEntered = false
        private var isOpen = false

        func wait() async {
            isEntered = true
            while !isOpen {
                await Task.yield()
            }
        }

        func waitUntilEntered() async {
            while !isEntered {
                await Task.yield()
            }
        }

        func open() {
            isOpen = true
        }
    }

    /// A tenth of a second of silence as AAC.
    private static func shortAudio() throws -> Data {
        let url = URL.temporaryDirectory.appending(path: "sound-\(UUID().uuidString).m4a")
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
}
#endif

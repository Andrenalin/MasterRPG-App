// @copyright André Trettin

#if canImport(Testing)
import AVFoundation
import CoreRPG
import Foundation
import Testing

@testable import AudioRPG

@MainActor
@Suite("Code audit 31: AudioRPG bugs")
struct CodeAudit31AudioBugTests {
    /// §5.36: the lock screen's Play after the playlist ended restarts it, like the in-app button.
    @Test("Remote Play after the playlist ended prepares the track again")
    func remotePlayAfterEndRestarts() async {
        let root = AudioRootModel.testRoot()
        let model = root.audioPlayerModel
        let track = PlaylistItem(
            id: UUID(),
            url: URL.temporaryDirectory.appending(path: "\(UUID().uuidString).m4a"),
            title: "Ended",
            subtitle: "MasterRPG",
            duration: CMTime(seconds: 30, preferredTimescale: 1)
        )
        model.playList = [track]
        model.currentItem = track
        model.isPlaybackComplete = true
        model.remoteCommandRouter = { _ in false }

        root.audioController.performRemoteCommand(.play)

        #expect(await awaitCondition { !model.isPlaybackComplete })
    }
}
#endif

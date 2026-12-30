// @copyright André Trettin

import AVKit
import CoreRPG
import SwiftUI

/// The detail viewer of a video photo: the video with the system's playback controls, looping
/// and muted until the user unmutes it. The poster frame shows until the file is on the device.
struct PhotoVideoPlayerView: View {
    let model: PhotoModel
    let poster: AKImage

    @Environment(PhotoRootModel.self) private var root

    @State private var player: PhotoLoopingPlayer?

    var body: some View {
        Group {
            if let player {
                VideoPlayer(player: player.player)
            } else {
                Image(akImage: poster)
                    .resizable()
                    .scaledToFit()
            }
        }
        .accessibilityLabel(model.name.isEmpty ? Text("Video", bundle: .module) : Text(model.name))
        .task(id: model.fileUrl) {
            let source = await root.fetchPhotoPlayback(for: model.id, useGame: false)
            guard !Task.isCancelled else { return }
            if let source {
                if let player {
                    player.replace(with: source)
                    // The view coming back runs this again for the same video, which `onDisappear` paused.
                    player.player.play()
                } else {
                    let newPlayer = PhotoLoopingPlayer(source: source)
                    player = newPlayer
                    newPlayer.player.play()
                }
            } else {
                player?.player.pause()
                player = nil
            }
        }
        .onDisappear {
            player?.player.pause()
        }
    }
}

/// An endlessly looping player of one video photo.
@MainActor
final class PhotoLoopingPlayer {
    let player = AVQueuePlayer()
    private var looper: AVPlayerLooper
    private var source: PhotoVideoSource

    init(source: PhotoVideoSource) {
        player.isMuted = true
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: source.url))
        self.source = source
    }

    func replace(with newSource: PhotoVideoSource) {
        guard newSource != source else { return }
        looper.disableLooping()
        player.removeAllItems()
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: newSource.url))
        source = newSource
        player.play()
    }
}

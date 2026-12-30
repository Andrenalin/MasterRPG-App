// @copyright André Trettin

import AVFoundation
import CoreRPG
import SwiftUI

/// An endlessly looping player for one animated map surface. The 2D map and the 3D table
/// each own one, so neither pauses the other.
///
/// The video's own sound is ambient, like a sound effect: it is neither part of the playlist nor
/// coordinated through SharePlay, so every device plays it from whenever its player started.
/// The map editor and the viewer stay silent (`playsSound` is `false`).
@MainActor
public final class MapAnimatedVideoPlayer {
    public let player: AVQueuePlayer
    public private(set) var source: PhotoVideoSource
    private var looper: AVPlayerLooper

    public init(source: PhotoVideoSource, playsSound: Bool = false) {
        let queuePlayer = AVQueuePlayer()
        queuePlayer.isMuted = !playsSound
        queuePlayer.volume = GameSoundEffect.volume
        queuePlayer.actionAtItemEnd = .advance
        looper = AVPlayerLooper(player: queuePlayer, templateItem: AVPlayerItem(url: source.url))
        player = queuePlayer
        self.source = source
    }

    /// Plays `newSource` instead, when it is another file or another version of it. The same
    /// source keeps playing without a restart: map syncs call this on every update.
    public func replace(with newSource: PhotoVideoSource) {
        guard newSource != source else { return }
        let wasPlaying = player.timeControlStatus != .paused
        looper.disableLooping()
        player.removeAllItems()
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: newSource.url))
        source = newSource
        if wasPlaying {
            player.play()
        }
    }

    public func play() {
        player.play()
    }

    public func pause() {
        player.pause()
    }
}

/// The animated map video in the same frame `MapOrientedImage` gives the photo: turned by
/// `degrees` and stretched over the whole canvas. `posterSize` is the video's upright size, which
/// the poster image has (the Photo module's `fetchPhotoImage` returns it). Takes no hits and
/// shows no playback controls.
struct MapAnimatedVideoView: View {
    let source: PhotoVideoSource
    let posterSize: CGSize
    let degrees: Double
    let canvasSize: CGSize
    let playsSound: Bool
    /// `false` with Reduce Motion, where the picture below stands still and the video only gives its sound.
    let showsPicture: Bool

    @Environment(\.scenePhase) private var scenePhase
    @State private var model: MapAnimatedVideoPlayer?

    private var rotatedSize: CGSize {
        ViewportGeometry.rotatedContentSize(posterSize, rotationDegrees: degrees)
    }

    private var horizontalScale: CGFloat {
        guard rotatedSize.width > 0 else { return 1 }
        return canvasSize.width / rotatedSize.width
    }

    private var verticalScale: CGFloat {
        guard rotatedSize.height > 0 else { return 1 }
        return canvasSize.height / rotatedSize.height
    }

    var body: some View {
        Group {
            if let model, showsPicture {
                MapAnimatedVideoLayerView(player: model.player)
            } else {
                Color.clear
            }
        }
        .frame(width: posterSize.width, height: posterSize.height)
        .rotationEffect(.degrees(ViewportGeometry.normalize(rotationDegrees: degrees)))
        .frame(width: rotatedSize.width, height: rotatedSize.height)
        .scaleEffect(x: horizontalScale, y: verticalScale)
        .frame(width: canvasSize.width, height: canvasSize.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            if let model {
                model.replace(with: source)
            } else {
                model = MapAnimatedVideoPlayer(source: source, playsSound: playsSound)
            }
            updatePlayback()
        }
        .onChange(of: source) {
            model?.replace(with: source)
        }
        .onChange(of: showsPicture) {
            updatePlayback()
        }
        .onChange(of: scenePhase) {
            // The system pauses video in the background and does not start it again.
            if scenePhase == .active {
                updatePlayback()
            }
        }
        .onDisappear {
            model?.pause()
        }
    }

    private func updatePlayback() {
        if showsPicture || playsSound {
            model?.play()
        } else {
            model?.pause()
        }
    }
}

#if os(macOS)
import AppKit

private struct MapAnimatedVideoLayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> MapAnimatedVideoNSView {
        let view = MapAnimatedVideoNSView()
        view.playerLayer.player = player
        return view
    }

    func updateNSView(_ view: MapAnimatedVideoNSView, context: Context) {
        if view.playerLayer.player !== player {
            view.playerLayer.player = player
        }
    }
}

private final class MapAnimatedVideoNSView: NSView {
    let playerLayer = AVPlayerLayer()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        playerLayer.videoGravity = .resize
        layer?.addSublayer(playerLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layout() {
        super.layout()
        playerLayer.frame = bounds
    }
}
#else
import UIKit

private struct MapAnimatedVideoLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> MapAnimatedVideoUIView {
        let view = MapAnimatedVideoUIView()
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: MapAnimatedVideoUIView, context: Context) {
        if view.playerLayer.player !== player {
            view.playerLayer.player = player
        }
    }
}

private final class MapAnimatedVideoUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        // swiftlint:disable:next force_cast
        layer as! AVPlayerLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        playerLayer.videoGravity = .resize
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}
#endif

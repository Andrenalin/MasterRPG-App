// @copyright André Trettin

import Foundation
import SnapshotTesting
import SwiftData
import SwiftUI
import Testing
import AVKit
import CoreRPG
@testable import AudioRPG

@MainActor
@Suite(.serialized, .snapshots, .tags(.snapshot))
struct AudioRPGGeneratedPreviewSnapshotTests {
    // snapshot-root: AudioRPG::AlbumArtworkView
    @Test("AlbumArtworkView")
    func snapshotAlbumArtworkView() async throws {
        try await assertPreviewSnapshot("AlbumArtworkView") {
            AudioRPG.AlbumArtworkView(artwork: nil, fallbackImage: Image(systemName: "music.note"), size: 128, cornerRadius: 16)
                .padding()
        }
    }

    // snapshot-root: AudioRPG::AudioPlayerBarView
    @Test("AudioPlayerBarView")
    func snapshotAudioPlayerBarView() async throws {
        try await assertPreviewSnapshot("AudioPlayerBarView") {
            AudioRPG.AudioPlayerBarView()
        }
    }

    // snapshot-root: AudioRPG::AudioPlayerMiniBarView
    @Test("AudioPlayerMiniBarView")
    func snapshotAudioPlayerMiniBarView() async throws {
        try await assertPreviewSnapshot("AudioPlayerMiniBarView") {
            ZStack {
                LinearGradient(
                    colors: [.blue.opacity(0.13), .purple.opacity(0.13)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()
                AudioRPG.AudioPlayerMiniBarView()
                    .padding()
            }
        }
    }

    // snapshot-root: AudioRPG::AudioPlayerScrubberView
    @Test("AudioPlayerScrubberView")
    func snapshotAudioPlayerScrubberView() async throws {
        try await assertPreviewSnapshot("AudioPlayerScrubberView") {
            AudioRPG.AudioPlayerScrubberView(currentTime: 92, totalDuration: 245, elapsedText: "01:32", onSeek: { _ in })
                .padding()
        }
    }

    // snapshot-root: AudioRPG::PlayerVolumeView
    @Test("PlayerVolumeView")
    func snapshotPlayerVolumeView() async throws {
        try await assertPreviewSnapshot("PlayerVolumeView") {
            AudioRPG.PlayerVolumeView(root: .preview, alignment: .bottomLeading)
        }
    }

    // snapshot-root: AudioRPG::SharingActionView
    @Test("SharingActionView")
    func snapshotSharingActionView() async throws {
        try await assertPreviewSnapshot("SharingActionView") {
            AudioRPG.SharingActionView(itemId: AudioModel.previewId, showPlayControl: true)
                .padding()
                .contrastSnapshotBackground()
        }
    }

    // snapshot-root: AudioRPG::SongInfoView
    @Test("SongInfoView")
    func snapshotSongInfoView() async throws {
        try await assertPreviewSnapshot("SongInfoView") {
            AudioRPG.SongInfoView(title: "The Tavern at Midnight", artist: "MasterRPG Orchestra")
                .padding()
        }
    }

    // snapshot-root: AudioRPG::ToolbarVolumeButtonView
    @Test("ToolbarVolumeButtonView")
    func snapshotToolbarVolumeButtonView() async throws {
        try await assertPreviewSnapshot("ToolbarVolumeButtonView") {
            AudioRPG.ToolbarVolumeButtonView(root: .preview, showsPlayer: false)
        }
    }

    // snapshot-root: AudioRPG::ToolbarVolumeSliderView
    @Test("ToolbarVolumeSliderView")
    func snapshotToolbarVolumeSliderView() async throws {
        try await assertPreviewSnapshot("ToolbarVolumeSliderView") {
            AudioRPG.ToolbarVolumeSliderView(root: .preview)
        }
    }

    // snapshot-root: AudioRPG::AudioPlayPauseButton
    @Test("AudioPlayPauseButton")
    func snapshotAudioPlayPauseButton() async throws {
        try await assertPreviewSnapshot("AudioPlayPauseButton") {
            AudioRPG.AudioPlayPauseButton(itemId: AudioModel.previewId)
                .padding()
        }
    }

    // snapshot-root: AudioRPG::AudioRootView
    @Test("AudioRootView")
    func snapshotAudioRootView() async throws {
        try await assertPreviewSnapshot("AudioRootView") {
            ManagedNavigationStack {
                AudioRPG.AudioRootView(restoresState: false)
            }
        }
    }

    // snapshot-root: AudioRPG::LinkRootView
    @Test("LinkRootView")
    func snapshotLinkRootView() async throws {
        try await assertPreviewSnapshot("LinkRootView") {
            AudioRPG.LinkRootView(type: .window, itemSelectionModel: ItemSelectionModel())
        }
    }

    // snapshot-root: AudioRPG::AudioRouteDestinationView
    @Test("AudioRouteDestinationView")
    func snapshotAudioRouteDestinationView() async throws {
        try await assertPreviewSnapshot("AudioRouteDestinationView") {
            AudioRPG.AudioRouteDestinationView(itemId: AudioModel.previewId)
        }
    }

    // snapshot-root: AudioRPG::InlineRowViewer
    @Test("InlineRowViewer")
    func snapshotInlineRowViewer() async throws {
        try await assertPreviewSnapshot("InlineRowViewer") {
            AudioRPG.InlineRowViewer(source: ItemRowModel(itemId: MockData.previewId, typeId: .pdf))
                .contrastSnapshotBackground()
        }
    }

    private func assertPreviewSnapshot<Content: View>(
        _ name: String,
        @ViewBuilder content: () -> Content
    ) async throws {
        let container = try await AudioRPGGeneratedPreviewSnapshotTestsFixtureCache.modelContainer()
        assertRepositorySnapshot(
            of: content()
                .modifier(MockRootViewModifier())
                .environment(AppFocusModel())
                .environment(SearchBarVisibleModel())
                .modelContainer(container)
                .deterministicSnapshotEnvironment()
                .transaction { transaction in
                    transaction.animation = nil
                    transaction.disablesAnimations = true
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background),
            as: .screen(),
            named: name
        )
    }
}

@MainActor
private enum AudioRPGGeneratedPreviewSnapshotTestsFixtureCache {
    private static var cachedContainer: ModelContainer?

    static func modelContainer() async throws -> ModelContainer {
        if let cachedContainer {
            return cachedContainer
        }
        let container = try await MockData.makeSharedContext()
        cachedContainer = container
        return container
    }
}

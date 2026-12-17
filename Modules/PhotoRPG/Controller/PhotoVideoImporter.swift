// @copyright André Trettin

import AVFoundation
import CoreRPG
import Foundation

/// Prepares a video for a Photo item so every game can share it: an H.264 `.mp4` of at most
/// 1920 px, with its sound, that stays well under the game's single-message limit
/// (`GameLimits.fitsOneMessage`, about 75 MB). A source that already fits is used as it is.
enum PhotoVideoImporter {
    /// The largest stored video. Below the game's single-message limit with room for the
    /// Base64 growth of the transfer.
    static let maximumBytes = 60_000_000

    /// The longest edge a stored video keeps.
    static let maximumLongSide: CGFloat = 1920

    /// Export presets from the biggest to the smallest; the first result that fits is kept.
    private static let presets = [
        AVAssetExportPreset1920x1080,
        AVAssetExportPreset1280x720,
        AVAssetExportPreset960x540,
    ]

    struct Prepared: Sendable {
        let url: URL
        /// A temporary copy to remove after the import; `false` for the untouched source.
        let isTemporary: Bool

        func cleanUp() {
            guard isTemporary else { return }
            try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        }
    }

    enum ImportError: LocalizedError {
        case unreadable
        case noVideoTrack
        case tooLarge
        case exportFailed

        var errorDescription: String? {
            switch self {
            case .unreadable:
                String(localized: "The video could not be read.", bundle: .module)
            case .noVideoTrack:
                String(localized: "The file contains no video.", bundle: .module)
            case .tooLarge:
                String(localized: "The video is too long to share in a game, even after it was made smaller.", bundle: .module)
            case .exportFailed:
                String(localized: "The video could not be converted.", bundle: .module)
            }
        }
    }

    /// The video to import for `source`: the source itself when it is a small `.mp4`, otherwise a
    /// converted copy. `onProgress` reports 0...1 on the main actor while converting.
    /// Cancelling the calling task stops the conversion and removes the partial file.
    @concurrent
    static func prepare(
        _ source: URL,
        onProgress: @escaping @MainActor @Sendable (Double) -> Void
    ) async throws -> Prepared {
        let securityScope = source.startSecurityScopedAccess()
        defer { securityScope.stop() }

        let asset = AVURLAsset(url: source)
        guard let isPlayable = try? await asset.load(.isPlayable), isPlayable else { throw ImportError.unreadable }
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else { throw ImportError.noVideoTrack }
        let size = await PhotoVideoPoster.displaySize(at: source) ?? .zero
        let byteCount = (try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? .max
        if source.pathExtension.lowercased() == "mp4",
           max(size.width, size.height) <= maximumLongSide, byteCount <= maximumBytes {
            // Copied, so the import never depends on the source's security scope or location.
            return try copy(of: source)
        }

        let composition = try await composition(of: asset, videoTrack: videoTrack)
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder
            .appending(path: source.deletingPathExtension().lastPathComponent, directoryHint: .notDirectory)
            .appendingPathExtension("mp4")
        do {
            for preset in presets {
                try Task.checkCancellation()
                try? FileManager.default.removeItem(at: destination)
                try await export(composition, preset: preset, to: destination, onProgress: onProgress)
                let exportedBytes = (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? .max
                if exportedBytes <= maximumBytes {
                    return Prepared(url: destination, isTemporary: true)
                }
            }
            throw ImportError.tooLarge
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    private static func copy(of source: URL) throws -> Prepared {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appending(path: source.lastPathComponent, directoryHint: .notDirectory)
        try FileManager.default.copyItem(at: source, to: destination)
        return Prepared(url: destination, isTemporary: true)
    }

    /// The video track with its rotation, plus the first audio track: the map plays the sound as
    /// an ambient loop. Other tracks (subtitles, extra languages) only cost size.
    private static func composition(of asset: AVURLAsset, videoTrack: AVAssetTrack) async throws -> AVMutableComposition {
        let composition = AVMutableComposition()
        let duration = try await asset.load(.duration)
        let range = CMTimeRange(start: .zero, duration: duration)
        guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ImportError.exportFailed
        }
        try track.insertTimeRange(range, of: videoTrack, at: .zero)
        track.preferredTransform = try await videoTrack.load(.preferredTransform)
        if let audioTrack = try await asset.loadTracks(withMediaType: .audio).first,
           let sound = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try sound.insertTimeRange(range, of: audioTrack, at: .zero)
        }
        return composition
    }

    /// `AVAssetExportSession` is not `Sendable`, but its `states(updateInterval:)` stream and
    /// `export(to:as:)` are designed to run side by side (Apple's own usage), and nothing else
    /// touches the session.
    private struct ExportSessionBox: @unchecked Sendable {
        let session: AVAssetExportSession
    }

    private static func export(
        _ composition: AVMutableComposition,
        preset: String,
        to destination: URL,
        onProgress: @escaping @MainActor @Sendable (Double) -> Void
    ) async throws {
        guard let exportSession = AVAssetExportSession(asset: composition, presetName: preset) else {
            throw ImportError.exportFailed
        }
        let session = ExportSessionBox(session: exportSession)
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                for await state in session.session.states(updateInterval: 0.2) {
                    if case .exporting(let progress) = state {
                        await onProgress(progress.fractionCompleted)
                    }
                }
            }
            group.addTask {
                try await session.session.export(to: destination, as: .mp4)
            }
            // The state stream ends with the export; the first error cancels the other task.
            do {
                try await group.waitForAll()
            } catch {
                group.cancelAll()
                throw error
            }
        }
    }
}

// @copyright André Trettin

import AVFoundation
import CoreRPG
import Foundation
import RPGResourcesDebug
import Testing

@testable import PhotoRPG

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// A photo root holding the three example photos.
@MainActor
private func videoTestRoot() async throws -> PhotoRootModel {
    let root = PhotoRootModel.testRoot()
    await root.itemController.resetData()
    await root.gameController.reset()
    let url = try #require(
        ResourcesDebug.bundle.url(forResource: ResourcesDebug.photoTestData, withExtension: "gmz")
    )
    _ = try await root.importController.importUrl(from: url).value
    return root
}

/// The sample is 500 × 888 px, 10 s, with an AAC audio track.
private let sampleVideoSize = CGSize(width: 500, height: 888)

@Suite("Video photos")
struct PhotoVideoTests {
    @Test(
        "The media kind follows the file extension, case-insensitively",
        arguments: [
            ("mp4", PhotoMediaKind.video),
            ("MP4", .video),
            ("m4v", .video),
            ("mov", .video),
            ("jpg", .image),
            ("jpeg", .image),
            ("png", .image),
            ("heic", .image),
            ("", .image),
        ]
    )
    func mediaKind(pathExtension: String, expected: PhotoMediaKind) {
        #expect(PhotoMediaKind(pathExtension: pathExtension) == expected)
        let fileUrl = FileUrl(
            fileId: UUID(),
            url: URL(filePath: "/Photo/Map.\(pathExtension)"),
            location: .newCloud,
            module: "photo",
            relativeUrl: nil
        )
        #expect(fileUrl.mediaKind == expected)
    }

    @Test("The photo module imports videos as well as images")
    @MainActor
    func importTypes() {
        let types = ModuleConfiguration().fileTypes
        #expect(types.contains(.image))
        #expect(types.contains(.movie))
    }

    @Test("The poster frame is the upright first frame at the video's size")
    func posterFrame() async throws {
        let url = try #require(ResourcesDebug.animatedBattleMapUrl)
        let poster = try #require(await PhotoVideoPoster.poster(at: url, maxPixelSize: 8192))
        #expect(poster.size == sampleVideoSize)
        let displaySize = try #require(await PhotoVideoPoster.displaySize(at: url))
        #expect(displaySize == sampleVideoSize)
    }

    @Test("The poster is scaled down to the requested size and never up")
    func posterIsBounded() async throws {
        let url = try #require(ResourcesDebug.animatedBattleMapUrl)
        let small = try #require(await PhotoVideoPoster.poster(at: url, maxPixelSize: 256))
        #expect(max(small.size.width, small.size.height) <= 256)
        // The aspect ratio survives the scaling.
        #expect(abs(small.size.width / small.size.height - sampleVideoSize.width / sampleVideoSize.height) < 0.01)
        let large = try #require(await PhotoVideoPoster.poster(at: url, maxPixelSize: 4096))
        #expect(large.size == sampleVideoSize)
    }

    @Test("An mp4 with sound loses the sound, and the silent result is then imported as it is")
    func soundIsRemovedOnce() async throws {
        let url = try #require(ResourcesDebug.animatedBattleMapUrl)
        let sampleAsset = AVURLAsset(url: url)
        #expect(try await !sampleAsset.loadTracks(withMediaType: .audio).isEmpty)

        let silent = try await PhotoVideoImporter.prepare(url) { _ in }
        defer { silent.cleanUp() }
        #expect(silent.url.pathExtension == "mp4")
        #expect(try await AVURLAsset(url: silent.url).loadTracks(withMediaType: .audio).isEmpty)

        // Already silent, small and an mp4: kept byte for byte (as a copy), not converted again.
        let kept = try await PhotoVideoImporter.prepare(silent.url) { _ in }
        defer { kept.cleanUp() }
        #expect(kept.url != silent.url)
        #expect(try Data(contentsOf: kept.url) == Data(contentsOf: silent.url))
    }

    @Test("Another container is converted to a silent mp4 within the limits")
    func otherContainerIsConverted() async throws {
        let source = try #require(ResourcesDebug.animatedBattleMapUrl)
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // The same bytes under another extension take the conversion path.
        let copy = folder.appending(path: "Battle Map.m4v")
        try FileManager.default.copyItem(at: source, to: copy)

        let prepared = try await PhotoVideoImporter.prepare(copy) { _ in }
        defer { prepared.cleanUp() }

        #expect(prepared.url.pathExtension == "mp4")
        #expect(prepared.url.deletingPathExtension().lastPathComponent == "Battle Map")
        let byteCount = try #require(try prepared.url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        #expect(byteCount <= PhotoVideoImporter.maximumBytes)
        let asset = AVURLAsset(url: prepared.url)
        #expect(try await asset.loadTracks(withMediaType: .audio).isEmpty)
        let size = try #require(await PhotoVideoPoster.displaySize(at: prepared.url))
        #expect(size.width / size.height > 0.5 && size.width / size.height < 0.6)
    }

    @Test("A file without video is refused")
    func fileWithoutVideoIsRefused() async throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
        try Data("not a video".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        await #expect(throws: (any Error).self) {
            _ = try await PhotoVideoImporter.prepare(url) { _ in }
        }
    }

    @Test("A video photo reports its poster as the image and offers the video to play")
    @MainActor
    func playbackOfVideoPhoto() async throws {
        let root = try await videoTestRoot()
        let photoId = try #require(root.itemController.itemDataModel.items.first)
        let source = try #require(ResourcesDebug.animatedBattleMapUrl)
        let videoUrl = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
        try FileManager.default.copyItem(at: source, to: videoUrl)
        defer { try? FileManager.default.removeItem(at: videoUrl) }
        root.itemController.itemOrEmpty(for: photoId).fileUrl = FileUrl(
            fileId: UUID(), url: videoUrl, location: .other, module: "photo", relativeUrl: nil
        )

        let playback = try #require(await root.fetchPhotoPlayback(for: photoId, useGame: false))
        #expect(playback.url.pathExtension == "mp4")

        let (image, _) = try #require(await root.fetchPhotoImage(for: photoId, useGame: false))
        #expect(image.size == sampleVideoSize)

        let geometry = try #require(await root.fetchPhotoGeometry(for: photoId, useGame: false))
        #expect(geometry.size == sampleVideoSize)
    }

    @Test("An image photo has no video to play")
    @MainActor
    func noPlaybackForImagePhoto() async throws {
        let root = try await videoTestRoot()
        let photoId = try #require(root.itemController.itemDataModel.items.first)
        #expect(await root.fetchPhotoPlayback(for: photoId, useGame: false) == nil)
        #expect(await root.fetchPhotoPlayback(for: nil, useGame: false) == nil)
    }
}

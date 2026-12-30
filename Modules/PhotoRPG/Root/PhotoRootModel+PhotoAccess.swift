// @copyright André Trettin

import CoreRPG
import Foundation

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Photo-access API surface (thumbnail/image fetch, list, cleanup, repair) — extracted
/// from PhotoRootModel.swift's own constructor/property-declaration bulk. See CODE_AUDIT §9.10.
public extension PhotoRootModel {
    /// Lightweight source for callers that only need a small preview (e.g. a Map
    /// room-crop thumbnail) — decodes a downsampled image via ImageIO instead of the
    /// full-resolution decode that `fetchPhotoImage` performs, and reports the scale
    /// to map rects defined in the original image's pixel space.
    @MainActor
    func fetchPhotoThumbnailSource(for id: UUID?, maxPixelSize: CGFloat) async -> (image: AKImage, scale: CGFloat, degrees: Double)? {
        guard let id, let item = await itemController.item(for: id), let fileUrl = item.fileUrl,
              let fileUrlDataController else { return nil }
        if !fileUrl.hasUnconvertedData, await !fileUrlDataController.isAvailableWithoutDownloading(fileUrl) {
            return nil
        }
        if fileUrl.mediaKind == .video {
            guard let result = await fileUrlDataController.videoPoster(for: fileUrl, maxPixelSize: maxPixelSize) else { return nil }
            return (result.image, result.scale, item.degrees)
        }
        guard let result = await fileUrlDataController.resolvedImage(
            for: fileUrl,
            decodeData: { AKImage.downsampledThumbnailWithScale(from: $0, maxPixelSize: maxPixelSize) },
            decodeUrl: { AKImage.downsampledThumbnailWithScale(from: $0, maxPixelSize: maxPixelSize) }
        ) else { return nil }
        return (result.image, result.scale, item.degrees)
    }

    @MainActor
    func fetchPhotoImage(for id: UUID?, useGame: Bool) async -> (AKImage, Double)? {
        guard let id else { return nil }
        let model = useGame ? gameController.gameItem(for: id) : itemController.itemOrEmpty(for: id)

        // Await `loadImage` directly instead of wrapping it in an unstructured `Task`:
        // an unstructured `Task` isn't cancelled when this function's own task is
        // (e.g. a `.task(id:)` cancelling on rapid photo navigation), so it would keep
        // decoding/downloading in the background after the caller stopped caring. See
        // CODE_AUDIT §3.1.
        guard let image = await editController.loadImage(cacheType: .image, item: model, itemId: model.id, fileUrl: model.fileUrl) else { return nil }
        return (image, model.degrees)
    }

    /// The playable video of a video photo, `nil` for an image photo and while the video file is
    /// not on this device (a game peer still receiving it, an evicted iCloud file): the poster
    /// frame `fetchPhotoImage` returns is shown meanwhile. Never starts a download.
    @MainActor
    func fetchPhotoPlayback(for id: UUID?, useGame: Bool) async -> PhotoVideoSource? {
        guard let id, let fileUrlDataController else { return nil }
        let model = useGame ? gameController.gameItem(for: id) : itemController.itemOrEmpty(for: id)
        guard let fileUrl = model.fileUrl, fileUrl.mediaKind == .video,
              await fileUrlDataController.isAvailableWithoutDownloading(fileUrl),
              let url = await fileUrlDataController.url(for: fileUrl, action: { (url: URL?) in url })
        else { return nil }
        return PhotoVideoSource(url: url, contentHash: fileUrl.contentHash)
    }

    /// The size and rotation `fetchPhotoImage` would report, for callers that only measure the
    /// photo (e.g. the map repair, which runs for every map). The size comes from the file header,
    /// so no photo is decoded; a photo that is not downloaded, has no readable header or exceeds the
    /// decode bound goes through `fetchPhotoImage`.
    @MainActor
    func fetchPhotoGeometry(for id: UUID?, useGame: Bool) async -> (size: CGSize, degrees: Double)? {
        guard let id else { return nil }
        let model = useGame ? gameController.gameItem(for: id) : itemController.itemOrEmpty(for: id)
        if let fileUrl = model.fileUrl, let fileUrlDataController, fileUrl.mediaKind == .video,
           await fileUrlDataController.isAvailableWithoutDownloading(fileUrl),
           let size = await fileUrlDataController.videoDisplaySize(for: fileUrl) {
            return (size, model.degrees)
        }
        if let fileUrl = model.fileUrl, let fileUrlDataController,
           await fileUrlDataController.isAvailableWithoutDownloading(fileUrl),
           let size = await fileUrlDataController.resolvedImage(
               for: fileUrl,
               decodeData: { AKImage.boundedDecodedSize(from: $0) },
               decodeUrl: { AKImage.boundedDecodedSize(from: $0) }
           ) {
            return (size, model.degrees)
        }
        guard let (image, degrees) = await fetchPhotoImage(for: id, useGame: useGame) else { return nil }
        return (image.size, degrees)
    }

}

#if !os(tvOS)
import CoreGraphics
import GeneratorRPG

public extension PhotoRootModel {
    /// The photo of `id` as a bounded, upright image for the Apple Intelligence analysis, or `nil`
    /// when it is not downloaded or cannot be decoded.
    /// The single analysis of one photo the user opened downloads an evicted photo; only the
    /// batch skips placeholders. See CODE_AUDIT_30 §5.47.
    @MainActor
    func fetchPhotoAnalysisImage(for id: UUID) async -> CGImage? {
        await itemController.analysisImage(for: id, downloadsPlaceholder: true)
    }
}

extension ItemController {
    /// The photo of `id` as a bounded, upright image for the Apple Intelligence analysis, or `nil`
    /// when it is not downloaded or cannot be decoded. Used by the single photo analysis and the
    /// batch "Extract Information".
    /// - Parameter downloadsPlaceholder: `true` for the single analysis, which downloads an
    ///   evicted photo; the batch passes `false`. See CODE_AUDIT_30 §5.47.
    @MainActor
    func analysisImage(
        for id: UUID, downloadsPlaceholder: Bool = false,
        maximumPixelSize: Int = PhotoSummaryAnalyzerConstants.maximumPixelSize
    ) async -> CGImage? {
        guard let item = await item(for: id), let fileUrl = item.fileUrl,
              fileUrl.mediaKind == .image,
              let fileUrlDataController else { return nil }
        // A dataless iCloud placeholder is skipped, not downloaded: a batch extraction over many
        // photos must not fetch the whole selection. See CODE_AUDIT_29 §5.23.
        if await !fileUrlDataController.isAvailableWithoutDownloading(fileUrl) {
            guard downloadsPlaceholder else { return nil }
            do {
                try await fileUrlDataController.download(fileUrl: fileUrl)
            } catch {
                return nil
            }
        }
        return await fileUrlDataController.resolvedImage(
            for: fileUrl,
            decodeData: { PhotoAnalysisImage.decode(data: $0, maximumPixelSize: maximumPixelSize) },
            decodeUrl: { PhotoAnalysisImage.decode(url: $0, maximumPixelSize: maximumPixelSize) }
        )
    }
}
#endif

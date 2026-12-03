// @copyright André Trettin

import AVFoundation
import CoreRPG
import Foundation

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The still frame and the size of a video photo. A video photo is an image photo whose pixels are
/// this poster frame, so every consumer that only needs a picture (thumbnails, the map's fog tile,
/// the loupe, the tile editor, the 3D board's size) works unchanged.
enum PhotoVideoPoster {
    /// The same bound `AKImage` puts on a decoded photo.
    static let maximumPixelSize: CGFloat = 8192

    /// The first frame upright (the track's rotation applied), scaled down to fit
    /// `maxPixelSize`, never up.
    @concurrent
    static func poster(at url: URL, maxPixelSize: CGFloat) async -> AKImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        let bound = min(maxPixelSize, maximumPixelSize)
        generator.maximumSize = CGSize(width: bound, height: bound)
        guard let result = try? await generator.image(at: .zero) else { return nil }
        return AKImage.posterImage(result.image)
    }

    /// The size the video is shown at: the natural size with the track's rotation applied.
    @concurrent
    static func displaySize(at url: URL) async -> CGSize? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (naturalSize, transform) = try? await track.load(.naturalSize, .preferredTransform) else {
            return nil
        }
        let rectangle = CGRect(origin: .zero, size: naturalSize).applying(transform)
        let size = CGSize(width: abs(rectangle.width), height: abs(rectangle.height))
        return size.width > 0 && size.height > 0 ? size : nil
    }
}

extension FileUrlDataController {
    /// The poster frame of a video photo and its scale against the video's display size (what
    /// `AKImage.downsampledThumbnailWithScale` reports for an image).
    func videoPoster(for fileUrl: FileUrl, maxPixelSize: CGFloat) async -> (image: AKImage, scale: CGFloat)? {
        await url(for: fileUrl) { (url: URL?) async -> (image: AKImage, scale: CGFloat)? in
            guard let url,
                  let image = await PhotoVideoPoster.poster(at: url, maxPixelSize: maxPixelSize) else { return nil }
            let displayLongSide = await PhotoVideoPoster.displaySize(at: url).map { max($0.width, $0.height) } ?? 0
            let posterLongSide = max(image.size.width, image.size.height)
            let scale = displayLongSide > 0 ? posterLongSide / displayLongSide : 1
            return (image, scale)
        }
    }

    /// The display size of a video photo, read from the track without decoding a frame.
    func videoDisplaySize(for fileUrl: FileUrl) async -> CGSize? {
        await url(for: fileUrl) { (url: URL?) async -> CGSize? in
            guard let url else { return nil }
            return await PhotoVideoPoster.displaySize(at: url)
        }
    }
}

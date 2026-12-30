// @copyright André Trettin

import CoreGraphics
import Foundation
import UniformTypeIdentifiers

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// What a Photo item holds. Derived from the stored file's extension, so no model field (and no
/// CloudKit migration) is needed: a video photo is an image photo whose pixels are a poster frame.
public enum PhotoMediaKind: Sendable, Hashable {
    case image
    case video

    /// The file extensions a video photo is stored with.
    public static let videoExtensions: Set<String> = ["mp4", "m4v", "mov"]

    public init(pathExtension: String?) {
        guard let pathExtension else {
            self = .image
            return
        }
        self = Self.videoExtensions.contains(pathExtension.lowercased()) ? .video : .image
    }

    /// The types the Photo module imports.
    public static let importTypes: [UTType] = [.image, .movie]

    /// Whether a picked file is a movie of any kind (also avi, mpg or 3gp): it has to go through the video import, which
    /// stores one of `videoExtensions`. Stored as it is, it would count as a picture.
    public static func isMovie(pathExtension: String) -> Bool {
        videoExtensions.contains(pathExtension.lowercased()) || UTType(filenameExtension: pathExtension)?.conforms(to: .movie) == true
    }
}

public extension FileUrl {
    /// `.video` for an `mp4`/`m4v`/`mov` file, `.image` otherwise.
    var mediaKind: PhotoMediaKind {
        PhotoMediaKind(pathExtension: fileExtension)
    }
}

/// A local, playable video file of a Photo item. `contentHash` is the identity of the bytes: a
/// replaced file (same url) is a different source and restarts the player.
public struct PhotoVideoSource: Sendable, Hashable {
    public let url: URL
    public let contentHash: String?

    public init(url: URL, contentHash: String?) {
        self.url = url
        self.contentHash = contentHash
    }
}

public extension AKImage {
    /// An image holding exactly the pixels of `cgImage`, one point per pixel on every platform
    /// (the macOS bitmap rep avoids the backing-scale doubling of `NSImage(cgImage:size:)`, see
    /// `downsampledThumbnail`).
    static func posterImage(_ cgImage: CGImage) -> AKImage {
#if os(macOS)
        let image = NSImage(size: NSSize(width: cgImage.width, height: cgImage.height))
        image.addRepresentation(NSBitmapImageRep(cgImage: cgImage))
        return image
#else
        return UIImage(cgImage: cgImage)
#endif
    }
}

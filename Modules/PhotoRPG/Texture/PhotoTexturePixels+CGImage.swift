// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

extension PhotoTexturePixels {
    /// `image` scaled to `width` x `height` (stretched, so the caller crops to the aspect it wants first), with its
    /// transparency flattened to black.
    init?(image: CGImage, width: Int, height: Int) {
        guard width > 0, height > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        // `noneSkipLast` leaves the fourth byte undefined.
        for index in stride(from: 3, to: bytes.count, by: 4) { bytes[index] = 255 }
        self.init(width: width, height: height, bytes: bytes)
    }

    func cgImage() -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    /// The bitmap as a JPEG file, `nil` when it cannot be encoded.
    func jpegData(quality: Double = 0.9) -> Data? {
        cgImage()?.jpegData(quality: quality)
    }
}

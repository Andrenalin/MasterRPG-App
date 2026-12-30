// @copyright André Trettin

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public extension CGImage {
    /// The image as a PNG file; `nil` when it cannot be encoded.
    func pngData() -> Data? {
        encoded(as: .png, properties: nil)
    }

    /// The image as a JPEG file; `nil` when it cannot be encoded. Without a `quality` (0 to 1) ImageIO's own is used.
    func jpegData(quality: Double? = nil) -> Data? {
        encoded(as: .jpeg, properties: quality.map { [kCGImageDestinationLossyCompressionQuality: $0] as CFDictionary })
    }

    private func encoded(as type: UTType, properties: CFDictionary?) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, self, properties)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}

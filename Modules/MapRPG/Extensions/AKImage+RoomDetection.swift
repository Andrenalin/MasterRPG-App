// @copyright André Trettin

import CoreRPG
import SwiftUI

extension AKImage {
    /// An upright bitmap of the image, its longest edge at most `maxPixelSize`, for the room
    /// detection. Through SwiftUI, so the image's orientation is applied the way the map shows it.
    @MainActor
    func roomDetectionBitmap(maxPixelSize: CGFloat) -> CGImage? {
        let source = fixedSize
        guard source.width.isFinite, source.height.isFinite, source.width > 0, source.height > 0 else { return nil }
        let factor = min(1, maxPixelSize / max(source.width, source.height))
        let target = CGSize(width: max(1, (source.width * factor).rounded()), height: max(1, (source.height * factor).rounded()))
        let renderer = ImageRenderer(
            content: Image(akImage: self)
                .resizable()
                .frame(width: target.width, height: target.height)
        )
        renderer.scale = 1
        return renderer.cgImage
    }
}

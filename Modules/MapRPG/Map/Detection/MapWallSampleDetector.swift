// @copyright André Trettin

import CoreGraphics
import Foundation

/// What the user marked a sample as.
enum MapWallSampleKind: Sendable, Equatable, CaseIterable {
    case wall
    case door
}

/// A spot on the map the user tapped on a wall or a door.
struct MapWallSample: Identifiable, Sendable, Equatable {
    let id = UUID()
    let kind: MapWallSampleKind
    /// Where the user tapped, in map (content) coordinates.
    let seed: CGPoint
}

/// Finds the walls of a map from examples: the user taps on a wall (and on a door), and every
/// pixel that has about the color of a tapped spot and is connected to it counts as a wall (or a
/// door). Tapping several spots covers walls of different colors and walls a door cuts apart.
/// The rooms between the walls are found like in the automatic wall detection; a door closes its
/// opening like a wall does.
enum MapWallSampleDetector {
    /// The most two colors may differ, as the distance between their RGB values at tolerance 1,
    /// to count as the same.
    static let colorDistance: Float = 40
    /// A gap in the matching pixels up to about twice this wide is bridged, so that the noise of
    /// the picture does not cut a wall apart.
    static let bridgeRadius = 1
    /// The smoothing of the picture: light, because a wall is thin.
    static let medianRadius = 1
    /// The color of a sample is the mean of the pixels up to this far from the tapped one.
    static let sampleRadius = 1

    @concurrent
    static func prepare(image: CGImage, degrees: Double, canvasSize: CGSize) async -> MapFillPicture? {
        await MapRoomFiller.prepare(image: image, degrees: degrees, canvasSize: canvasSize, medianRadius: medianRadius)
    }

    /// - Parameters:
    ///   - samples: the spots the user tapped, at least one.
    ///   - tolerance: scales how far a color may differ; 1 is the default.
    @concurrent
    static func detect(in picture: MapFillPicture, samples: [MapWallSample], tolerance: Double) async -> MapWallDetection {
        findWalls(in: picture, samples: samples, tolerance: tolerance)
    }

    /// The walls and doors found as a barrier for the fill tool, one flag per pixel of the
    /// analysed picture: a doorway is closed, so a room does not run out through it.
    static func barrier(of detection: MapWallDetection) -> [Bool] {
        MapRoomDetector.sealedWalls(
            detection.mask.map { $0 != MapWallDetection.free },
            width: detection.width,
            height: detection.height
        )
    }

    static func findWalls(in picture: MapFillPicture, samples: [MapWallSample], tolerance: Double) -> MapWallDetection {
        let width = picture.width
        let height = picture.height
        guard width > 0, height > 0, picture.canvasSize.width > 0, picture.canvasSize.height > 0 else { return .empty }
        let scaleX = picture.canvasSize.width / CGFloat(width)
        let scaleY = picture.canvasSize.height / CGFloat(height)
        let pixels = picture.pixels

        // The color and the pixel of every sample that lies on the picture.
        struct Reference {
            let kind: MapWallSampleKind
            let color: (Int32, Int32, Int32)
            let index: Int
        }
        var references: [Reference] = []
        for sample in samples {
            let x = Int((sample.seed.x / scaleX).rounded(.down))
            let y = Int((sample.seed.y / scaleY).rounded(.down))
            guard x >= 0, y >= 0, x < width, y < height else { continue }
            var sums: (Int32, Int32, Int32) = (0, 0, 0)
            var counted: Int32 = 0
            for row in max(y - sampleRadius, 0)...min(y + sampleRadius, height - 1) {
                for column in max(x - sampleRadius, 0)...min(x + sampleRadius, width - 1) {
                    let offset = (row * width + column) * 3
                    sums.0 += Int32(pixels[offset])
                    sums.1 += Int32(pixels[offset + 1])
                    sums.2 += Int32(pixels[offset + 2])
                    counted += 1
                }
            }
            references.append(Reference(
                kind: sample.kind,
                color: (sums.0 / counted, sums.1 / counted, sums.2 / counted),
                index: y * width + x
            ))
        }
        guard !references.isEmpty else { return .empty }

        // Which pixels have the color of a wall sample, which that of a door sample.
        let limit = colorDistance * Float(tolerance)
        let limitSquared = Int32(limit * limit)
        var isWallColor = [Bool](repeating: false, count: width * height)
        var isDoorColor = [Bool](repeating: false, count: width * height)
        for reference in references {
            let target = reference.color
            for index in 0..<width * height {
                let offset = index * 3
                let r = Int32(pixels[offset]) - target.0
                let g = Int32(pixels[offset + 1]) - target.1
                let b = Int32(pixels[offset + 2]) - target.2
                guard r * r + g * g + b * b <= limitSquared else { continue }
                if reference.kind == .wall {
                    isWallColor[index] = true
                } else {
                    isDoorColor[index] = true
                }
            }
        }
        let matching = MapRoomDetector.erode(
            MapRoomDetector.dilate(
                zip(isWallColor, isDoorColor).map { $0 || $1 },
                width: width,
                height: height,
                radius: bridgeRadius
            ),
            width: width,
            height: height,
            radius: bridgeRadius
        )

        // The matching pixels that connect to a tapped spot.
        var reached = [Bool](repeating: false, count: width * height)
        var stack: [Int32] = []
        for reference in references where !reached[reference.index] {
            reached[reference.index] = true
            stack.append(Int32(reference.index))
        }
        while let index32 = stack.popLast() {
            let index = Int(index32)
            let x = index % width
            let y = index / width
            if x > 0, matching[index - 1], !reached[index - 1] { reached[index - 1] = true; stack.append(Int32(index - 1)) }
            if x < width - 1, matching[index + 1], !reached[index + 1] { reached[index + 1] = true; stack.append(Int32(index + 1)) }
            if y > 0, matching[index - width], !reached[index - width] { reached[index - width] = true; stack.append(Int32(index - width)) }
            if y < height - 1, matching[index + width], !reached[index + width] { reached[index + width] = true; stack.append(Int32(index + width)) }
        }

        var mask = [UInt8](repeating: MapWallDetection.free, count: width * height)
        for index in mask.indices where reached[index] {
            // A color both kinds of sample match is a wall; so is a pixel only the bridging added.
            mask[index] = isDoorColor[index] && !isWallColor[index] ? MapWallDetection.door : MapWallDetection.wall
        }
        return MapRoomDetector.detection(mask: mask, width: width, height: height, canvasSize: picture.canvasSize)
    }
}

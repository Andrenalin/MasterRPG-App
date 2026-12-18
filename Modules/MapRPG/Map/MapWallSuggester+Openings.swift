// @copyright André Trettin

import CoreGraphics
import Foundation

extension MapWallSuggester {
    /// How much smaller than the drawn shape, in its own size, a door or window may be and still be one.
    static let openingSizeRange = 0.5...2.2
    /// How much of its enclosing rectangle a shape must fill to be a door or window (an arc or a blob does not).
    static let minimumOpeningFill = 0.6
    /// How much of a shape may lie on a door or window the map already has.
    static let maximumOpeningOverlap = 0.5

    /// Finds the doors or windows that look like the one the user drew: the same colour and grain, about the same size, and
    /// shaped like a rectangle. Unlike a wall, a door or window is a shape of its own that need not join the drawn one, so
    /// every group of matching pixels is looked at, and each that fits becomes one rectangle at any angle.
    /// - Parameters:
    ///   - seed: The outline of the door or window the user drew, in bitmap pixels.
    ///   - covered: The outlines of the doors and windows the map has, in bitmap pixels. They are not suggested again.
    /// - Returns: The doors or windows, nearest to `seed` first.
    static func openings(in bitmap: MapWallBitmap, seed: [CGPoint], covered: [[CGPoint]]) -> [Candidate] {
        guard let match = matchingPixels(in: bitmap, seed: seed),
              let drawn = MapWallGeometry.minimumRectangle(of: seed), drawn.length > 0, drawn.width > 0 else { return [] }
        let width = bitmap.width, height = bitmap.height

        var coveredMask = match.seedMask
        for polygon in covered {
            let filled = MapWallRaster.fill(polygon, width: width, height: height)
            for index in coveredMask.indices where filled[index] { coveredMask[index] = true }
        }
        coveredMask = MapWallMorphology.dilate(coveredMask, width: width, height: height)

        // The pixels of the picture at the edge of a shape do not match (their features are mixed with what lies beside the
        // shape), so a found shape is a little smaller than the door: half of `edgeLoss` is added on every side, and half a
        // pixel for the pixel itself.
        let growth = edgeLoss / 2 + 0.5
        let center = MapWallRaster.centroid(of: seed)
        let drawnArea = drawn.length * drawn.width
        var found: [Candidate] = []
        for group in MapWallGeometry.components(of: match.matching, width: width, height: height) {
            // A speck, or something much bigger than the drawn door: a floor, a wall of the same colour.
            guard Double(group.count) >= drawnArea * 0.15, Double(group.count) <= drawnArea * 4 else { continue }
            let overlap = Double(group.count(where: { coveredMask[$0] })) / Double(group.count)
            guard overlap <= maximumOpeningOverlap else { continue }
            let points = group.map { CGPoint(x: Double($0 % width) + 0.5, y: Double($0 / width) + 0.5) }
            guard let shape = MapWallGeometry.minimumRectangle(of: points) else { continue }
            let length = shape.length + 2 * growth, thickness = shape.width + 2 * growth
            guard Double(group.count) / (length * thickness) >= minimumOpeningFill,
                  openingSizeRange.contains(length / drawn.length),
                  openingSizeRange.contains(thickness / drawn.width) else { continue }
            let half = CGPoint(x: shape.direction.x * length / 2, y: shape.direction.y * length / 2)
            let corners = MapStructureShape.rectangle(
                from: CGPoint(x: shape.center.x - half.x, y: shape.center.y - half.y),
                to: CGPoint(x: shape.center.x + half.x, y: shape.center.y + half.y),
                thickness: thickness
            )
            guard !corners.isEmpty else { continue }
            found.append(Candidate(
                corners: corners,
                distance: Int(hypot(shape.center.x - center.x, shape.center.y - center.y).rounded())
            ))
        }
        found.sort { first, second in
            if first.distance != second.distance { return first.distance < second.distance }
            let a = first.corners[0], b = second.corners[0]
            return a.y != b.y ? a.y < b.y : a.x < b.x
        }
        return Array(found.prefix(maximumCandidates))
    }
}

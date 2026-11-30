// @copyright André Trettin

#if os(iOS) || os(macOS) || os(visionOS)
import RealityKit

/// A cylinder that can be open in the middle: the token's base, ring and hover outline. An open
/// one is a flat tube, so the map shows through its hole.
enum PinTubeMesh {
    private static let segmentCount = 64

    /// A closed cylinder without `innerRadius`, otherwise a tube with that hole. Centred on the
    /// origin like `MeshResource.generateCylinder`. Falls back to the closed cylinder if the tube
    /// cannot be generated.
    @MainActor
    static func make(height: Float, outerRadius: Float, innerRadius: Float?) -> MeshResource {
        guard let innerRadius, innerRadius > 0, innerRadius < outerRadius,
              let tube = try? MeshResource.generate(from: [descriptor(height: height, outerRadius: outerRadius, innerRadius: innerRadius)])
        else {
            return .generateCylinder(height: height, radius: outerRadius)
        }
        return tube 
    }

    /// Four vertex circles (outer top, outer bottom, inner top, inner bottom), joined by the top
    /// and bottom rings and the outer and inner walls, each wound counter-clockwise seen from its
    /// outside. The token materials are unlit, so the mesh has no normals.
    static func descriptor(height: Float, outerRadius: Float, innerRadius: Float) -> MeshDescriptor {
        let count = segmentCount
        let top = height / 2
        let bottom = -height / 2
        var positions: [SIMD3<Float>] = []
        positions.reserveCapacity(count * 4)
        for (radius, y) in [(outerRadius, top), (outerRadius, bottom), (innerRadius, top), (innerRadius, bottom)] {
            for index in 0 ..< count {
                let angle = Float(index) / Float(count) * 2 * .pi
                positions.append(SIMD3(radius * cos(angle), y, radius * sin(angle)))
            }
        }

        func outerTop(_ index: Int) -> UInt32 { UInt32(index % count) }
        func outerBottom(_ index: Int) -> UInt32 { UInt32(count + index % count) }
        func innerTop(_ index: Int) -> UInt32 { UInt32(2 * count + index % count) }
        func innerBottom(_ index: Int) -> UInt32 { UInt32(3 * count + index % count) }

        var indices: [UInt32] = []
        indices.reserveCapacity(count * 24)
        for index in 0 ..< count {
            let next = index + 1
            indices += [outerTop(index), innerTop(index), outerTop(next)]
            indices += [innerTop(index), innerTop(next), outerTop(next)]
            indices += [outerBottom(index), outerBottom(next), innerBottom(index)]
            indices += [innerBottom(index), outerBottom(next), innerBottom(next)]
            indices += [outerTop(index), outerTop(next), outerBottom(index)]
            indices += [outerBottom(index), outerTop(next), outerBottom(next)]
            indices += [innerTop(index), innerBottom(index), innerTop(next)]
            indices += [innerBottom(index), innerBottom(next), innerTop(next)]
        }

        var descriptor = MeshDescriptor(name: "PinTube")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.primitives = .triangles(indices)
        return descriptor
    }
}
#endif

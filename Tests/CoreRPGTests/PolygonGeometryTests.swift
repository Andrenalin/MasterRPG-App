// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import Testing

@testable import CoreRPG

/// CODE_AUDIT_32 §9.3: the one polygon helper of the maps and the 3D table.
@Suite("Polygon geometry")
struct PolygonGeometryTests {
    private let square = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10), CGPoint(x: 0, y: 10)]

    @Test("A point is inside an outline or outside it", arguments: [
        (CGPoint(x: 5, y: 5), true), (CGPoint(x: 15, y: 5), false), (CGPoint(x: -1, y: 5), false), (CGPoint(x: 5, y: 11), false)
    ])
    func contains(point: CGPoint, isInside: Bool) {
        #expect(PolygonGeometry.contains(square, point) == isInside)
        #expect(PolygonGeometry.contains(square.reversed(), point) == isInside, "whichever way round it was drawn")
    }

    @Test("Where an outline runs twice around the same ground, it is inside, as it is filled on screen")
    func nonZeroWinding() {
        // The square, drawn twice: even-odd would call its middle outside.
        #expect(PolygonGeometry.contains(square + square, CGPoint(x: 5, y: 5)))
    }

    @Test("A notch of a concave outline is outside")
    func concave() {
        let notched = [
            CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10), CGPoint(x: 5, y: 2), CGPoint(x: 0, y: 10)
        ]

        #expect(!PolygonGeometry.contains(notched, CGPoint(x: 5, y: 8)))
        #expect(PolygonGeometry.contains(notched, CGPoint(x: 1, y: 2)))
    }

    @Test("Fewer than three corners enclose nothing")
    func degenerate() {
        #expect(!PolygonGeometry.contains([CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 10)], CGPoint(x: 5, y: 5)))
        #expect(PolygonGeometry.distance(from: .zero, to: []) == .infinity)
        #expect(PolygonGeometry.area(of: [CGPoint(x: 1, y: 2), CGPoint(x: 3, y: 4)]) == 0)
        #expect(PolygonGeometry.centroid(of: []) == .zero)
    }

    @Test("The nearest point of a segment stays on it, also for a segment of no length")
    func nearest() {
        let start = CGPoint(x: 0, y: 0), end = CGPoint(x: 10, y: 0)

        #expect(PolygonGeometry.nearest(to: CGPoint(x: 4, y: 3), onSegment: start, end) == CGPoint(x: 4, y: 0))
        #expect(PolygonGeometry.nearest(to: CGPoint(x: 14, y: 3), onSegment: start, end) == end)
        #expect(PolygonGeometry.distance(from: CGPoint(x: 14, y: 3), toSegment: start, end) == 5)
        #expect(PolygonGeometry.distance(from: CGPoint(x: 3, y: 4), toSegment: start, start) == 5)
    }

    @Test("The distance to an outline is zero inside it, the distance to its edges is not")
    func distances() {
        let middle = CGPoint(x: 5, y: 4)

        #expect(PolygonGeometry.distance(from: middle, to: square) == 0)
        #expect(PolygonGeometry.distance(from: middle, toEdgesOf: square) == 4)
        #expect(PolygonGeometry.distance(from: CGPoint(x: 13, y: 14), to: square) == 5)
    }

    @Test("The area has the sign of the way round")
    func area() {
        #expect(PolygonGeometry.signedArea(of: square) == 100)
        #expect(PolygonGeometry.signedArea(of: square.reversed()) == -100)
        #expect(PolygonGeometry.area(of: square.reversed()) == 100)
        #expect(PolygonGeometry.centroid(of: square) == CGPoint(x: 5, y: 5))
    }
}
#endif

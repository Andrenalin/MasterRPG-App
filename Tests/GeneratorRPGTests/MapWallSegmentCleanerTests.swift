// @copyright André Trettin

#if !os(tvOS)

import CoreGraphics
import Foundation
import Testing

@testable import GeneratorRPG

/// The model's coordinates are checked in code, because it is not exact with them.
@Suite("Map wall segment cleaner")
struct MapWallSegmentCleanerTests {
    private func units(_ startX: Int, _ startY: Int, _ endX: Int, _ endY: Int) -> MapWallSegmentCleaner.Units {
        MapWallSegmentCleaner.Units(startX: startX, startY: startY, endX: endX, endY: endY)
    }

    @Test("Units become fractions of the picture")
    func fractions() {
        let segments = MapWallSegmentCleaner.segments(from: [units(0, 250, 1000, 250)])

        #expect(segments == [MapWallSegment(start: CGPoint(x: 0, y: 0.25), end: CGPoint(x: 1, y: 0.25))])
    }

    @Test("Coordinates outside the picture are moved to its edge")
    func clamping() {
        let segments = MapWallSegmentCleaner.segments(from: [units(-40, 500, 1200, 500)])

        #expect(segments == [MapWallSegment(start: CGPoint(x: 0, y: 0.5), end: CGPoint(x: 1, y: 0.5))])
    }

    @Test("A segment without a length is dropped")
    func tooShort() {
        let segments = MapWallSegmentCleaner.segments(from: [units(300, 300, 300, 300), units(300, 300, 302, 301)])

        #expect(segments.isEmpty)
    }

    @Test("The same wall twice, in either direction, stays once")
    func duplicates() {
        let segments = MapWallSegmentCleaner.segments(from: [units(100, 100, 600, 100), units(600, 100, 100, 100)])

        #expect(segments.count == 1)
    }

    @Test("Corners that miss each other by a few units become one corner")
    func cornersSnap() {
        let segments = MapWallSegmentCleaner.segments(from: [units(100, 100, 600, 100), units(604, 97, 600, 500)])

        #expect(segments.count == 2)
        #expect(segments[0].end == segments[1].start)
    }

    @Test("Ends further apart than the corner radius stay apart")
    func farCornersStay() {
        let segments = MapWallSegmentCleaner.segments(from: [units(100, 100, 600, 100), units(640, 100, 640, 500)])

        #expect(segments[0].end != segments[1].start)
    }
}

#endif

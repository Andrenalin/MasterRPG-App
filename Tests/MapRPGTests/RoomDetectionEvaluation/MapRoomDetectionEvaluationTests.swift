// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import Foundation
import Testing

@testable import MapRPG

@Suite("Room detection: the evaluation corpus and its scoring")
struct MapRoomEvaluationScoringTests {
    private static let canvas = CGSize(width: 400, height: 300)

    private static func rectangle(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> [CGPoint] {
        [CGPoint(x: x, y: y), CGPoint(x: x + width, y: y), CGPoint(x: x + width, y: y + height), CGPoint(x: x, y: y + height)]
    }

    @Test("The same room scores a full overlap")
    func identicalRooms() {
        let room = Self.rectangle(40, 40, 200, 150)
        let score = MapRoomScore.score(expected: [room], detected: [room], canvasSize: Self.canvas)

        #expect(score.overlaps[0] > 0.97)
        #expect(score.foundCount == 1)
        #expect(score.recall == 1)
        #expect(score.precision == 1)
    }

    @Test("A room next to the expected one does not match it")
    func disjointRooms() {
        let score = MapRoomScore.score(
            expected: [Self.rectangle(10, 10, 100, 100)],
            detected: [Self.rectangle(200, 150, 100, 100)],
            canvasSize: Self.canvas
        )

        #expect(score.overlaps == [0])
        #expect(score.foundCount == 0)
        #expect(score.precision == 0)
    }

    @Test("Half of a room's width is below the match threshold, three quarters above")
    func partialOverlap() {
        let expected = Self.rectangle(40, 40, 200, 100)
        let half = MapRoomScore.score(expected: [expected], detected: [Self.rectangle(40, 40, 100, 100)], canvasSize: Self.canvas)
        let most = MapRoomScore.score(expected: [expected], detected: [Self.rectangle(40, 40, 150, 100)], canvasSize: Self.canvas)

        #expect(half.overlaps[0] < MapRoomScore.matchThreshold + 0.03)
        #expect(most.overlaps[0] > 0.7)
        #expect(most.foundCount == 1)
    }

    @Test("One detected room is taken by one expected room only, and extra rooms cost precision")
    func oneToOneMatching() {
        let large = Self.rectangle(20, 20, 300, 200)
        let small = Self.rectangle(20, 20, 150, 200)
        let score = MapRoomScore.score(expected: [large, small], detected: [large], canvasSize: Self.canvas)

        #expect(score.foundCount == 1)
        #expect(score.recall == 0.5)

        let extra = MapRoomScore.score(
            expected: [large],
            detected: [large, Self.rectangle(330, 230, 50, 50)],
            canvasSize: Self.canvas
        )
        #expect(extra.recall == 1)
        #expect(extra.precision == 0.5)
    }

    @Test("The deepest point of a room is inside it, away from the edge")
    func deepestPoint() throws {
        let grid = MapRoomGrid(canvasSize: Self.canvas)
        let room = Self.rectangle(100, 60, 200, 100)
        let point = try #require(grid.mask(of: room).deepestPoint(scale: grid.scale))

        #expect(abs(point.y - 110) < 15)
        #expect(point.x > 100 && point.x < 300)
    }

    @Test("The test maps load with their photos and expected rooms")
    func corpusLoads() throws {
        let maps = try MapRoomEvaluationCorpus.load()

        #expect(maps.count >= 15)
        for map in maps {
            #expect(map.image.width > 0, "\(map.name)")
            #expect(map.canvasSize.width == CGFloat(map.image.width), "\(map.name): the content size is the photo's")
            #expect(map.canvasSize.height == CGFloat(map.image.height), "\(map.name): the content size is the photo's")
            for room in map.rooms {
                let bounds = try #require(room.polygon.bounds)
                #expect(bounds.width > 0 && bounds.height > 0, "\(map.name): \(room.name)")
            }
        }
        #expect(maps.reduce(0) { $0 + $1.rooms.count } >= 200)
    }
}

/// Runs every approach over the corpus and writes the comparison. Slow (minutes, in a Debug
/// build), so it only runs when `ROOM_DETECTION_EVAL` is set:
///
///     TEST_RUNNER_ROOM_DETECTION_EVAL=1 xcodebuild test … -only-testing:MapRPGTests/MapRoomDetectionEvaluationTests
///
/// `TEST_RUNNER_ROOM_DETECTION_EVAL_DIRECTORY` names a folder for the Markdown report and one
/// overlay picture per map and approach (expected rooms green, detected rooms red).
@Suite("Room detection: evaluation of the approaches", .serialized)
struct MapRoomDetectionEvaluationTests {
    private static let isEnabled = ProcessInfo.processInfo.environment["ROOM_DETECTION_EVAL"] != nil

    /// Every approach, or only those whose name contains one of the comma separated words of
    /// `ROOM_DETECTION_EVAL_DETECTORS` (for example `Pick walls`).
    static var detectors: [any MapRoomEvaluationDetector] {
        let all = allDetectors
        guard let filter = ProcessInfo.processInfo.environment["ROOM_DETECTION_EVAL_DETECTORS"], !filter.isEmpty else { return all }
        let words = filter.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        return all.filter { detector in words.contains { detector.name.localizedStandardContains($0) } }
    }

    private static var allDetectors: [any MapRoomEvaluationDetector] {
        var detectors: [any MapRoomEvaluationDetector] = [
            MapWallsToRoomsEvaluationDetector(),
            MapTapFillEvaluationDetector(),
            MapWallSamplesEvaluationDetector(tapCount: 4),
            MapWallSamplesEvaluationDetector(tapCount: 10),
            MapWallSamplesFillEvaluationDetector(tapCount: 4, usesColor: true),
            MapWallSamplesFillEvaluationDetector(tapCount: 10, usesColor: true),
            MapWallSamplesFillEvaluationDetector(tapCount: 4, usesColor: false)
        ]
#if !os(tvOS)
        if #available(anyAppleOS 27.0, *) {
            detectors += [
                MapFoundationModelsOutlinesEvaluationDetector(showsGrid: true),
                MapFoundationModelsOutlinesEvaluationDetector(showsGrid: false),
                MapFoundationModelsCentersEvaluationDetector()
            ]
        }
#endif
        return detectors
    }

    @Test("Scores of every approach on the test maps", .enabled(if: isEnabled))
    func evaluate() async throws {
        var maps = try MapRoomEvaluationCorpus.load()
        // `ROOM_DETECTION_EVAL_MAP_LIMIT` keeps only the first maps, for a quick look.
        if let limit = ProcessInfo.processInfo.environment["ROOM_DETECTION_EVAL_MAP_LIMIT"].flatMap({ Int($0) }) {
            maps = Array(maps.prefix(limit))
        }
        let directoryPath = ProcessInfo.processInfo.environment["ROOM_DETECTION_EVAL_DIRECTORY"]
        let directory = directoryPath.map { URL(filePath: $0, directoryHint: .isDirectory) }

        let detectors = Self.detectors
        let results = await MapRoomEvaluationReport.run(detectors: detectors, maps: maps, overlayDirectory: directory)
        let report = MapRoomEvaluationReport.markdown(results: results, detectors: detectors)
        print(report)
        if let directory {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try report.write(to: directory.appending(path: "Report.md"), atomically: true, encoding: .utf8)
        }

        #expect(results.count == maps.count * detectors.count)
    }
}
#endif

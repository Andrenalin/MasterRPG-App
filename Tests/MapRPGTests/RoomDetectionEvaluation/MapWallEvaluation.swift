// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import MapRPG

/// What a wall detector found on one map, on the coarse grid of `MapRoomGrid`.
struct MapWallEvaluationOutput: Sendable {
    /// `true` where the detector sees wall, rows from the top.
    let cells: [Bool]
    let polygons: [[CGPoint]]
}

/// One way to find the walls of a map.
struct MapWallEvaluationDetector: Sendable {
    let name: String
    let detect: @Sendable (MapRoomEvaluationMap) async -> MapWallEvaluationOutput

    /// The wall mask the room detection starts from: the closed outlines of the picture.
    static let outlineMask = MapWallEvaluationDetector(name: "Outline mask") { map in
        let detection = await MapRoomDetector.detectWalls(image: map.image, degrees: map.degrees, canvasSize: map.canvasSize)
        return MapWallEvaluationOutput(
            cells: cells(of: detection, in: MapRoomGrid(canvasSize: map.canvasSize)),
            polygons: []
        )
    }

    /// The wall polygons the editor saves.
    static let polygons = polygons(named: "Wall polygons", settings: .standard)

    static func polygons(named name: String, settings: MapWallExtractor.Settings) -> MapWallEvaluationDetector {
        MapWallEvaluationDetector(name: name) { map in
            let detection = await MapWallExtractor.extract(image: map.image, degrees: map.degrees, canvasSize: map.canvasSize, settings: settings)
            return polygonOutput(of: detection, map: map)
        }
    }

    private static func polygonOutput(of detection: MapWallDetection, map: MapRoomEvaluationMap) -> MapWallEvaluationOutput {
        let grid = MapRoomGrid(canvasSize: map.canvasSize)
        var cells = [Bool](repeating: false, count: grid.width * grid.height)
        for polygon in detection.polygons {
            let mask = grid.mask(of: polygon)
            for index in cells.indices where mask.cells[index] != 0 { cells[index] = true }
        }
        return MapWallEvaluationOutput(cells: cells, polygons: detection.polygons)
    }

    /// Variants of the extractor, to compare settings in one run.
    static var variants: [MapWallEvaluationDetector] {
        func variant(_ name: String, _ change: (inout MapWallExtractor.Settings) -> Void) -> MapWallEvaluationDetector {
            var settings = MapWallExtractor.Settings.standard
            change(&settings)
            return polygons(named: name, settings: settings)
        }
        return [
            variant("Variant largest thin") { $0.minimumShare = 0.001 },
            variant("Variant largest thin no grid removal") { $0.minimumShare = 0.001; $0.removesGrid = false },
            variant("Variant largest thin side 3") { $0.minimumShare = 0.001; $0.pieces.minimumRectangleSide = 3 },
            variant("Variant largest close 1/256") { $0.bodyRadiusDivisor = 256; $0.minimumShare = 0.002 },
            variant("Variant largest close 1/128 fat 1/40") { $0.bodyRadiusDivisor = 128; $0.fatRadiusDivisor = 40 }
        ]
    }

    /// The mask the extractor vectorizes (before the polygons), to see what the stages before keep.
    static let bodies = bodies(named: "Wall bodies", settings: .standard)

    static func bodies(named name: String, settings: MapWallExtractor.Settings) -> MapWallEvaluationDetector {
        MapWallEvaluationDetector(name: name) { map in
            guard let bitmap = MapRoomDetector.rasterize(map.image, degrees: map.degrees, canvasSize: map.canvasSize),
                  let bands = MapRoomDetector.outlineBands(bitmap: bitmap) else {
                return MapWallEvaluationOutput(cells: [], polygons: [])
            }
            let walls = MapWallExtractor.wallBodies(from: bands, width: bitmap.width, height: bitmap.height, settings: settings)
            let detection = MapWallDetection(
                width: bitmap.width,
                height: bitmap.height,
                mask: walls.map { $0 ? MapWallDetection.wall : MapWallDetection.free },
                overlay: nil,
                rooms: []
            )
            return MapWallEvaluationOutput(cells: cells(of: detection, in: MapRoomGrid(canvasSize: map.canvasSize)), polygons: [])
        }
    }

    /// The pixels of a detection's mask on the grid: a cell is wall if any pixel in it is.
    private static func cells(of detection: MapWallDetection, in grid: MapRoomGrid) -> [Bool] {
        var cells = [Bool](repeating: false, count: grid.width * grid.height)
        guard detection.width > 0, detection.height > 0 else { return cells }
        for y in 0..<detection.height {
            let row = min(grid.height - 1, y * grid.height / detection.height)
            for x in 0..<detection.width where detection.mask[y * detection.width + x] != MapWallDetection.free {
                cells[row * grid.width + min(grid.width - 1, x * grid.width / detection.width)] = true
            }
        }
        return cells
    }
}

/// How well detected walls lie along the borders of the expected rooms. The test maps hold rooms,
/// not walls, but the border of a room the user drew runs along a wall, so it stands in for the
/// wall. It is a rough measure: rooms are drawn generously and not every wall borders a listed room.
struct MapWallScore: Sendable {
    /// The share of the expected room borders that have a detected wall close by.
    let recall: Double
    /// The share of the detected wall that is close to an expected room border.
    let precision: Double
    /// The share of the picture the walls cover.
    let coverage: Double
    let polygonCount: Int
    let vertexCount: Int

    /// Cells of the grid: a border counts as found when a wall is within `recallDistance`; a wall
    /// counts as right when a border is within `precisionDistance`.
    static let recallDistance = 3
    static let precisionDistance = 8

    static func score(output: MapWallEvaluationOutput, map: MapRoomEvaluationMap) -> MapWallScore {
        let grid = MapRoomGrid(canvasSize: map.canvasSize)
        var borders = [Bool](repeating: false, count: grid.width * grid.height)
        for room in map.rooms {
            let mask = grid.mask(of: room.polygon)
            for y in 0..<grid.height {
                for x in 0..<grid.width where mask.cells[y * grid.width + x] != 0 {
                    let isEdge = x == 0 || y == 0 || x == grid.width - 1 || y == grid.height - 1
                        || mask.cells[y * grid.width + x - 1] == 0 || mask.cells[y * grid.width + x + 1] == 0
                        || mask.cells[(y - 1) * grid.width + x] == 0 || mask.cells[(y + 1) * grid.width + x] == 0
                    if isEdge { borders[y * grid.width + x] = true }
                }
            }
        }
        let nearWall = MapRoomDetector.dilate(output.cells, width: grid.width, height: grid.height, radius: recallDistance)
        let nearBorder = MapRoomDetector.dilate(borders, width: grid.width, height: grid.height, radius: precisionDistance)
        func share(of cells: [Bool], in other: [Bool]) -> Double {
            var total = 0, inside = 0
            for index in cells.indices where cells[index] {
                total += 1
                if other[index] { inside += 1 }
            }
            return total == 0 ? 0 : Double(inside) / Double(total)
        }
        return MapWallScore(
            recall: share(of: borders, in: nearWall),
            precision: share(of: output.cells, in: nearBorder),
            coverage: Double(output.cells.count { $0 }) / Double(output.cells.count),
            polygonCount: output.polygons.count,
            vertexCount: output.polygons.reduce(0) { $0 + $1.count }
        )
    }
}

struct MapWallEvaluationResult: Sendable {
    let mapName: String
    let detectorName: String
    let score: MapWallScore
    let seconds: Double
}

enum MapWallEvaluationReport {
    static func run(
        detectors: [MapWallEvaluationDetector],
        maps: [MapRoomEvaluationMap],
        overlayDirectory: URL?
    ) async -> [MapWallEvaluationResult] {
        var results: [MapWallEvaluationResult] = []
        for detector in detectors {
            for map in maps {
                let start = ContinuousClock.now
                let output = await detector.detect(map)
                let elapsed = ContinuousClock.now - start
                results.append(MapWallEvaluationResult(
                    mapName: map.name,
                    detectorName: detector.name,
                    score: MapWallScore.score(output: output, map: map),
                    seconds: Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
                ))
                if let overlayDirectory {
                    writeOverlay(map: map, output: output, detectorName: detector.name, directory: overlayDirectory)
                }
            }
        }
        return results
    }

    static func markdown(results: [MapWallEvaluationResult], detectors: [MapWallEvaluationDetector]) -> String {
        var lines: [String] = []
        for detector in detectors {
            let own = results.filter { $0.detectorName == detector.name }
            lines.append("## \(detector.name)")
            lines.append("")
            lines.append("| Map | Border recall | Wall precision | Coverage | Polygons | Vertices | Seconds |")
            lines.append("|---|---:|---:|---:|---:|---:|---:|")
            for result in own {
                let score = result.score
                lines.append("| \(result.mapName) | \(percent(score.recall)) | \(percent(score.precision)) | \(percent(score.coverage)) | \(score.polygonCount) | \(score.vertexCount) | \(oneDecimal(result.seconds)) |")
            }
            func median(_ value: (MapWallScore) -> Double) -> Double {
                let sorted = own.map { value($0.score) }.sorted()
                return sorted.isEmpty ? 0 : sorted[sorted.count / 2]
            }
            lines.append("")
            lines.append("**Median per map:** border recall \(percent(median(\.recall))), wall precision \(percent(median(\.precision))), coverage \(percent(median(\.coverage))).")
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    private static func oneDecimal(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }

    private static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded())) %"
    }

    /// The photo with the expected rooms outlined green and the detected walls filled red (as
    /// polygons when there are any, else the cells of the grid).
    private static func writeOverlay(map: MapRoomEvaluationMap, output: MapWallEvaluationOutput, detectorName: String, directory: URL) {
        let longEdge: CGFloat = 1400
        let scale = min(1, longEdge / max(map.canvasSize.width, map.canvasSize.height))
        let width = Int((map.canvasSize.width * scale).rounded())
        let height = Int((map.canvasSize.height * scale).rounded())
        guard width > 0, height > 0, let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }

        context.draw(map.image, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)

        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 0.4))
        context.setStrokeColor(CGColor(red: 1, green: 1, blue: 0, alpha: 0.9))
        context.setLineWidth(1 / scale)
        if output.polygons.isEmpty {
            let grid = MapRoomGrid(canvasSize: map.canvasSize)
            let cell = 1 / grid.scale
            for y in 0..<grid.height {
                for x in 0..<grid.width where output.cells[y * grid.width + x] {
                    context.fill(CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell, width: cell, height: cell))
                }
            }
        } else {
            for polygon in output.polygons where polygon.count >= 3 {
                context.addLines(between: polygon)
                context.closePath()
                context.drawPath(using: .fillStroke)
            }
        }
        context.setStrokeColor(CGColor(red: 0, green: 0.8, blue: 0.1, alpha: 1))
        context.setLineWidth(2 / scale)
        for room in map.rooms {
            context.addLines(between: room.polygon)
            context.closePath()
            context.strokePath()
        }

        guard let image = context.makeImage() else { return }
        let fileName = "\(sanitized(map.name)) - walls - \(sanitized(detectorName)).png"
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let destination = CGImageDestinationCreateWithURL(
            directory.appending(path: fileName) as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else { return }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
    }

    private static func sanitized(_ name: String) -> String {
        String(name.map { $0.isLetter || $0.isNumber ? $0 : "_" })
    }
}

/// Runs the wall detectors over the corpus and writes the comparison. Like the room evaluation it
/// only runs when `ROOM_DETECTION_EVAL` is set (see `MapRoomDetectionEvaluationTests`):
///
///     TEST_RUNNER_ROOM_DETECTION_EVAL=1 xcodebuild test … -only-testing:MapRPGTests/MapWallEvaluationTests
@Suite("Wall detection: evaluation of the detectors", .serialized)
struct MapWallEvaluationTests {
    private static let isEnabled = ProcessInfo.processInfo.environment["ROOM_DETECTION_EVAL"] != nil

    @Test("Border recall and wall precision on the test maps", .enabled(if: isEnabled))
    func evaluate() async throws {
        var maps = try MapRoomEvaluationCorpus.load()
        if let limit = ProcessInfo.processInfo.environment["ROOM_DETECTION_EVAL_MAP_LIMIT"].flatMap({ Int($0) }) {
            maps = Array(maps.prefix(limit))
        }
        let directoryPath = ProcessInfo.processInfo.environment["ROOM_DETECTION_EVAL_DIRECTORY"]
        let directory = directoryPath.map { URL(filePath: $0, directoryHint: .isDirectory) }

        var detectors = [MapWallEvaluationDetector.outlineMask, MapWallEvaluationDetector.bodies, MapWallEvaluationDetector.polygons]
            + MapWallEvaluationDetector.variants
        if let filter = ProcessInfo.processInfo.environment["ROOM_DETECTION_EVAL_DETECTORS"], !filter.isEmpty {
            let words = filter.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            detectors = detectors.filter { detector in words.contains { detector.name.localizedStandardContains($0) } }
        }
        let results = await MapWallEvaluationReport.run(detectors: detectors, maps: maps, overlayDirectory: directory)
        let report = MapWallEvaluationReport.markdown(results: results, detectors: detectors)
        print(report)
        if let directory {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try report.write(to: directory.appending(path: "WallReport.md"), atomically: true, encoding: .utf8)
        }
        #expect(results.count == maps.count * detectors.count)
    }
}
#endif

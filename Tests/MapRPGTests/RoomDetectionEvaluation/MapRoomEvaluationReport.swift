// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The result of one detector on one map.
struct MapRoomEvaluationResult: Sendable {
    let mapName: String
    let detectorName: String
    let score: MapRoomScore
    let seconds: Double
}

/// Runs detectors over the corpus and presents the scores as a table, so approaches can be
/// compared and a change shows in the numbers.
enum MapRoomEvaluationReport {
    static func run(
        detectors: [any MapRoomEvaluationDetector],
        maps: [MapRoomEvaluationMap],
        overlayDirectory: URL?
    ) async -> [MapRoomEvaluationResult] {
        var results: [MapRoomEvaluationResult] = []
        for detector in detectors {
            if let reason = detector.unavailableReason() {
                print("Skipped \(detector.name): \(reason)")
                continue
            }
            for map in maps {
                let start = ContinuousClock.now
                let detected = await detector.detect(in: map)
                let elapsed = ContinuousClock.now - start
                let score = MapRoomScore.score(
                    expected: map.rooms.map(\.polygon),
                    detected: detected,
                    canvasSize: map.canvasSize
                )
                results.append(MapRoomEvaluationResult(
                    mapName: map.name,
                    detectorName: detector.name,
                    score: score,
                    seconds: Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
                ))
                if let overlayDirectory {
                    writeOverlay(map: map, detected: detected, detectorName: detector.name, directory: overlayDirectory)
                }
            }
        }
        return results
    }

    /// A Markdown table per detector, with a line of totals: the share of the expected rooms found
    /// over all maps, and the mean of each map's share (so a map with many rooms does not decide).
    static func markdown(results: [MapRoomEvaluationResult], detectors: [any MapRoomEvaluationDetector]) -> String {
        var lines: [String] = []
        for detector in detectors {
            let own = results.filter { $0.detectorName == detector.name }
            lines.append("## \(detector.name)")
            lines.append("")
            if let reason = detector.unavailableReason() {
                lines.append("Not run: \(reason).")
                lines.append("")
                continue
            }
            lines.append("| Map | Rooms | Detected | Found ≥50 % | Found ≥30 % | Mean overlap | Area recall | Area precision | Pins/room | Seconds |")
            lines.append("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
            for result in own {
                let score = result.score
                lines.append("| \(result.mapName) | \(score.expectedCount) | \(score.detectedCount) | \(score.foundCount) | \(score.looseFoundCount) | \(percent(score.meanOverlap)) | \(percent(score.areaRecall)) | \(percent(score.areaPrecision)) | \(oneDecimal(score.pinsPerRoom)) | \(oneDecimal(result.seconds)) |")
            }
            let expected = own.reduce(0) { $0 + $1.score.expectedCount }
            let found = own.reduce(0) { $0 + $1.score.foundCount }
            let looseFound = own.reduce(0) { $0 + $1.score.looseFoundCount }
            let detected = own.reduce(0) { $0 + $1.score.detectedCount }
            func mean(_ value: (MapRoomScore) -> Double) -> Double {
                own.isEmpty ? 0 : own.reduce(0) { $0 + value($1.score) } / Double(own.count)
            }
            lines.append("")
            lines.append("**Total:** \(found) of \(expected) rooms found at 50 % overlap (\(percent(expected > 0 ? Double(found) / Double(expected) : 0))), \(looseFound) at 30 % (\(percent(expected > 0 ? Double(looseFound) / Double(expected) : 0))); \(detected) rooms detected\(detector.isAutomatic ? ", \(percent(detected > 0 ? Double(found) / Double(detected) : 0)) of them an expected room" : ""). Mean per map: overlap \(percent(mean(\.meanOverlap))), area recall \(percent(mean(\.areaRecall))), area precision \(percent(mean(\.areaPrecision))).")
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

    // MARK: - Overlay

    /// The photo with the expected rooms outlined in green and the detected ones filled red, as a
    /// PNG named after the map and the detector, to look at what a detector did.
    private static func writeOverlay(map: MapRoomEvaluationMap, detected: [[CGPoint]], detectorName: String, directory: URL) {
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
        // From here on points are the map's, rows from the top.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)

        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 0.28))
        context.setStrokeColor(CGColor(red: 1, green: 0, blue: 0, alpha: 0.9))
        context.setLineWidth(2 / scale)
        for polygon in detected where polygon.count >= 3 {
            context.addLines(between: polygon)
            context.closePath()
            context.drawPath(using: .fillStroke)
        }
        context.setStrokeColor(CGColor(red: 0, green: 0.8, blue: 0.1, alpha: 1))
        context.setLineWidth(3 / scale)
        for room in map.rooms {
            context.addLines(between: room.polygon)
            context.closePath()
            context.strokePath()
        }

        guard let image = context.makeImage() else { return }
        let fileName = "\(sanitized(map.name)) - \(sanitized(detectorName)).png"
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
#endif

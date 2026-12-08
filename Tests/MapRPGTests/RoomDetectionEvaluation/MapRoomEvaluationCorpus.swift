// @copyright André Trettin

#if canImport(Testing)
import CoreGraphics
import Foundation
import ImageIO
import RPGResourcesDebug

/// A room the user drew on a test map: the answer a detector is measured against.
struct MapRoomEvaluationRoom: Sendable {
    let name: String
    /// The outline in map (content) coordinates.
    let polygon: [CGPoint]
}

/// One map of the evaluation corpus: the photo and the rooms the user expects on it.
struct MapRoomEvaluationMap: Sendable {
    let name: String
    /// The map's content size; the rooms are in these coordinates.
    let canvasSize: CGSize
    let degrees: Double
    let image: CGImage
    let rooms: [MapRoomEvaluationRoom]
}

/// Reads the test maps from `TestMapsRoomDetection.gmz`, the app's own export file: the photo of
/// each map and the rooms the user drew on it. Maps without a photo or without rooms are skipped.
///
/// The file is a stream of modules (`GmzFileHeader`: item count, module token, version), each a
/// list of blocks (size, token, bytes). A `file` block belongs to the `item` block after it, and
/// the items are JSON.
enum MapRoomEvaluationCorpus {
    enum LoadError: Error {
        case fileMissing
        case malformed
    }

    private static let photoModuleToken = 1
    private static let mapModuleToken = 2
    private static let itemToken = 10_000
    private static let fileToken = 10_001

    static let fileName = "TestMapsRoomDetection"

    static func load() throws -> [MapRoomEvaluationMap] {
        guard let url = ResourcesDebug.bundle.url(forResource: fileName, withExtension: "gmz") else {
            throw LoadError.fileMissing
        }
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        var reader = Reader(data: data)
        // The stream's own header.
        for _ in 0..<3 { _ = try reader.counter() }

        var photoFiles: [String: Range<Int>] = [:]
        var mapItems: [[String: Any]] = []
        while !reader.isAtEnd {
            let count = try reader.counter()
            let token = try reader.counter()
            _ = try reader.counter()
            var pendingFile: Range<Int>?
            var itemsRead = 0
            while itemsRead < count {
                let size = try reader.counter()
                let blockToken = try reader.counter()
                let range = try reader.skip(size)
                switch blockToken {
                case fileToken:
                    pendingFile = range
                case itemToken:
                    itemsRead += 1
                    defer { pendingFile = nil }
                    guard token == photoModuleToken || token == mapModuleToken,
                          let json = try JSONSerialization.jsonObject(with: data.subdata(in: range)) as? [String: Any]
                    else { continue }
                    if token == photoModuleToken {
                        if let id = json["_id"] as? String, let pendingFile { photoFiles[id] = pendingFile }
                    } else {
                        mapItems.append(json)
                    }
                default:
                    throw LoadError.malformed
                }
            }
        }

        return mapItems.compactMap { json in
            map(from: json, photoFiles: photoFiles, data: data)
        }
    }

    private static func map(from json: [String: Any], photoFiles: [String: Range<Int>], data: Data) -> MapRoomEvaluationMap? {
        guard let name = crdtString(json["_name_"]),
              let width = number(json["_width"]), let height = number(json["_height"]),
              let photoId = (json["_photoId_"] as? [String: Any])?["_value"] as? String,
              let photoRange = photoFiles[photoId],
              let source = CGImageSourceCreateWithData(data.subdata(in: photoRange) as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }

        let entries = ((json["_entries_"] as? [String: Any])?["_value"] as? [[String: Any]]) ?? []
        let rooms = entries.compactMap { entry -> MapRoomEvaluationRoom? in
            guard let values = (entry["coordinates"] as? [String: Any])?["_value"] as? [[Double]] else { return nil }
            let polygon = values.compactMap { $0.count == 2 ? CGPoint(x: $0[0], y: $0[1]) : nil }
            guard polygon.count >= 3 else { return nil }
            return MapRoomEvaluationRoom(name: crdtString(entry["name"]) ?? "", polygon: polygon)
        }
        guard !rooms.isEmpty else { return nil }
        return MapRoomEvaluationMap(
            name: name,
            canvasSize: CGSize(width: width, height: height),
            degrees: number(json["_degrees"]) ?? 0,
            image: image,
            rooms: rooms
        )
    }

    private static func number(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }

    /// A text kept as a conflict-free value: `{"_crdtValue": {"_storage": {"value": …}}}`.
    private static func crdtString(_ value: Any?) -> String? {
        let storage = ((value as? [String: Any])?["_crdtValue"] as? [String: Any])?["_storage"] as? [String: Any]
        return storage?["value"] as? String
    }

    /// Reads the file's 32 bit little endian counters and blocks.
    private struct Reader {
        let data: Data
        var offset = 0

        var isAtEnd: Bool { offset >= data.count }

        mutating func counter() throws -> Int {
            guard offset + 4 <= data.count else { throw LoadError.malformed }
            let base = data.startIndex + offset
            let value = UInt32(data[base]) | UInt32(data[base + 1]) << 8 | UInt32(data[base + 2]) << 16 | UInt32(data[base + 3]) << 24
            offset += 4
            return Int(value)
        }

        /// The range of the next `size` bytes, which are skipped.
        mutating func skip(_ size: Int) throws -> Range<Int> {
            guard size >= 0, offset + size <= data.count else { throw LoadError.malformed }
            defer { offset += size }
            return (data.startIndex + offset)..<(data.startIndex + offset + size)
        }
    }
}
#endif

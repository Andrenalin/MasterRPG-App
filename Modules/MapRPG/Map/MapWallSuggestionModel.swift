// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

/// What the wall search is asked: the wall the user drew last, and every wall, door and window the map has already.
/// The points are in canvas coordinates.
struct MapWallSuggestionRequest: Equatable, Sendable {
    /// The outline of the wall to find the pattern in.
    var seed: [CGPoint]
    /// The outlines of the other walls, doors and windows, which are not suggested again.
    var covered: [[CGPoint]]
}

/// The picture a search reads, with what it takes to find its pixels on the canvas.
struct MapWallSearchInput: Sendable {
    var image: CGImage
    var canvasSize: CGSize
    /// The picture's size in the unit the editor draws it in.
    var imageSize: CGSize
    var degrees: Double
}

/// Finds the walls of a request in the map picture, in canvas coordinates.
enum MapWallSuggestionSearch {
    /// The thickness, in pixels, the drawn wall has in the bitmap the search reads: a thinner wall is too coarse to find, a
    /// thicker one only makes the search slower.
    static let targetThickness = 12.0
    static let longSideRange = 400...1200

    /// The walls like `request.seed`, nearest first, as four corners each. Runs off the caller's actor: it reads every pixel.
    @concurrent
    static func walls(for request: MapWallSuggestionRequest, in input: MapWallSearchInput) async -> [[CGPoint]] {
        let canvasThickness = MapWallRaster.thickness(of: request.seed)
        let canvasLongSide = Double(max(input.canvasSize.width, input.canvasSize.height))
        guard canvasThickness > 0, canvasLongSide > 0 else { return [] }
        let wanted = Int((targetThickness * canvasLongSide / canvasThickness).rounded())
        let pixels = max(input.image.width, input.image.height)
        let longSide = min(max(wanted, longSideRange.lowerBound), min(longSideRange.upperBound, pixels))
        guard let bitmap = MapWallBitmap(image: input.image, longSide: longSide) else { return [] }
        let space = MapWallBitmapSpace(
            canvasSize: input.canvasSize,
            imageSize: input.imageSize,
            degrees: input.degrees,
            bitmapSize: CGSize(width: bitmap.width, height: bitmap.height)
        )
        guard space.isValid else { return [] }
        let candidates = MapWallSuggester.candidates(
            in: bitmap,
            seed: request.seed.map(space.bitmapPoint(fromCanvas:)),
            covered: request.covered.map { $0.map(space.bitmapPoint(fromCanvas:)) }
        )
        return candidates.map { $0.corners.map(space.canvasPoint(fromBitmap:)) }
    }
}

/// The walls the editor suggests for the next `+`: found in the background while the user draws, so the button answers at
/// once, and shown as a dashed outline before it is pressed.
@MainActor @Observable
final class MapWallSuggestionModel {
    /// What `candidates` were found for.
    private(set) var request: MapWallSuggestionRequest?
    /// The walls found, nearest first, with the ones the user deleted left out when they are read.
    private(set) var candidates: [[CGPoint]] = []
    private(set) var isSearching = false
    /// Set while `+` waits for a search and adds the entry, so a second tap does not add another.
    var isAdding = false

    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var searchedRequest: MapWallSuggestionRequest?
    /// The outlines of the suggestions the user deleted again, so the same ones do not come back.
    @ObservationIgnored private var rejected: [[CGPoint]] = []
    /// The suggested outline of every entry made from a suggestion.
    @ObservationIgnored private var adopted: [UUID: [CGPoint]] = [:]

    /// The wall `+` adds next, `nil` when there is none.
    var next: [CGPoint]? {
        candidates.first { !isRejected($0) }
    }

    /// Looks for the walls of `request` unless that search was made or is running. A new request replaces the one running.
    func search(_ request: MapWallSuggestionRequest?, input: MapWallSearchInput?) {
        guard request != searchedRequest else { return }
        searchTask?.cancel()
        searchedRequest = request
        guard let request, let input else {
            self.request = nil
            candidates = []
            isSearching = false
            searchTask = nil
            return
        }
        isSearching = true
        searchTask = Task { [weak self] in
            let walls = await MapWallSuggestionSearch.walls(for: request, in: input)
            guard let self, !Task.isCancelled, self.searchedRequest == request else { return }
            self.request = request
            self.candidates = walls
            self.isSearching = false
        }
    }

    /// The wall to add for `request`: waits for the search of it, which is started when it has not been.
    func suggestion(for request: MapWallSuggestionRequest, input: MapWallSearchInput) async -> [CGPoint]? {
        search(request, input: input)
        await searchTask?.value
        guard self.request == request else { return nil }
        return next
    }

    /// Remembers that the entry `entryId` was made from the suggestion `outline`.
    func adopt(_ outline: [CGPoint], as entryId: UUID) {
        adopted[entryId] = outline
        candidates.removeAll { $0 == outline }
    }

    /// Called when the user deletes an entry: a deleted suggestion is not suggested again.
    func noteDeleted(_ entryId: UUID) {
        guard let outline = adopted.removeValue(forKey: entryId) else { return }
        rejected.append(outline)
    }

    /// Forgets what was found, because the picture or its turn changed. What the user deleted stays deleted.
    func invalidate() {
        searchTask?.cancel()
        searchTask = nil
        searchedRequest = nil
        request = nil
        candidates = []
        isSearching = false
    }

    /// Forgets everything, when another map is opened.
    func reset() {
        searchTask?.cancel()
        searchTask = nil
        searchedRequest = nil
        request = nil
        candidates = []
        rejected = []
        adopted = [:]
        isSearching = false
    }

    private func isRejected(_ outline: [CGPoint]) -> Bool {
        let center = MapWallRaster.centroid(of: outline)
        return rejected.contains { rejectedOutline in
            Self.contains(center, in: rejectedOutline) || Self.contains(MapWallRaster.centroid(of: rejectedOutline), in: outline)
        }
    }

    private static func contains(_ point: CGPoint, in polygon: [CGPoint]) -> Bool {
        guard polygon.count >= 3 else { return false }
        let path = CGMutablePath()
        path.addLines(between: polygon)
        path.closeSubpath()
        return path.contains(point)
    }
}

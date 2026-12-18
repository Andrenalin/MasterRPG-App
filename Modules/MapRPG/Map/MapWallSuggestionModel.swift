// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation

/// What the search is asked: the wall, door or window the user drew last, and what the map has already. The points are in
/// canvas coordinates. ("Wall" in the names of this file's types and of the editor's pending-wall functions also means a
/// door or window.)
struct MapWallSuggestionRequest: Equatable, Sendable {
    /// What is searched: `.wall`, `.door` or `.window`.
    var kind: MapRoomType
    /// The outline of the shape to find the pattern in.
    var seed: [CGPoint]
    /// The outlines that are not suggested again: for a wall every other wall, door and window, for a door or window the
    /// other doors and windows (a door lies in a wall).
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

/// What the room search is asked: the walls, doors and windows that enclose rooms, and the rooms the map has already. The
/// points are in canvas coordinates.
struct MapRoomSuggestionRequest: Equatable, Sendable {
    var structures: [[CGPoint]]
    var rooms: [[CGPoint]]
    var canvasSize: CGSize
}

/// Finds the rooms that the walls, doors and windows of a request enclose, in canvas coordinates.
enum MapRoomSuggestionSearch {
    /// Runs off the caller's actor: it fills and measures a bitmap of the map.
    @concurrent
    static func rooms(for request: MapRoomSuggestionRequest) async -> [[CGPoint]] {
        MapRoomSuggester.rooms(structures: request.structures, rooms: request.rooms, canvasSize: request.canvasSize)
    }
}

/// Finds the walls of a request in the map picture, in canvas coordinates.
enum MapWallSuggestionSearch {
    /// The thickness, in pixels, the drawn wall has in the bitmap the search reads: a thinner wall is too coarse to find, a
    /// thicker one only makes the search slower.
    static let targetThickness = 12.0
    static let longSideRange = 400...1200
    /// How many times the scan starts again from the farthest wall it found. It stops at the first round that finds nothing.
    static let maximumRounds = 8
    /// The most walls, doors or windows one search returns. A picture that has more is mostly texture, cracks and furniture
    /// of the colour of the walls, and a hundred pending shapes are already more than a person goes through.
    static let maximumShapes = 100
    /// How long a search may take before it stops starting new rounds. A Debug build is about a hundred times slower than a
    /// Release build, and the person waits behind a spinner.
    static let timeBudget = Duration.seconds(20)

    /// Every wall that follows `request.seed`, as four corners each, in the order they were found: the nearest first, then
    /// on from where the last one ends, until a scan finds no more, `maximumShapes` are found, `budget` is spent or the search
    /// is cancelled. Doors and windows are found in one pass, nearest first. Runs off the caller's actor: it reads every pixel.
    @concurrent
    static func walls(
        for request: MapWallSuggestionRequest,
        in input: MapWallSearchInput,
        budget: Duration = timeBudget
    ) async -> [[CGPoint]] {
        let deadline = ContinuousClock.now.advanced(by: budget)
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

        var seed = request.seed.map(space.bitmapPoint(fromCanvas:))
        var covered = request.covered.map { $0.map(space.bitmapPoint(fromCanvas:)) }
        // The colour and grain of every pixel, which is the same in every round.
        let features = MapWallSuggester.features(of: bitmap)
        var found: [[CGPoint]] = []
        guard request.kind == .wall else {
            found = MapWallSuggester.openings(in: bitmap, seed: seed, covered: covered, features: features).map(\.corners)
            return found.prefix(maximumShapes).map { $0.map(space.canvasPoint(fromBitmap:)) }
        }
        for _ in 0..<maximumRounds {
            let started = ContinuousClock.now
            let round = MapWallSuggester.candidates(in: bitmap, seed: seed, covered: covered, features: features)
            // The farthest wall is the last: the next round starts there and learns its pattern again.
            guard let farthest = round.last else { break }
            found += round.map(\.corners)
            // Another round takes about as long as this one did: it is not started when it would end after the deadline.
            let nextEnd = ContinuousClock.now.advanced(by: ContinuousClock.now - started)
            guard found.count < maximumShapes, nextEnd < deadline, !Task.isCancelled else { break }
            covered.append(seed)
            covered += round.map(\.corners)
            seed = farthest.corners
        }
        return found.prefix(maximumShapes).map { $0.map(space.canvasPoint(fromBitmap:)) }
    }
}

/// The walls the editor finds in the map picture. `+` scans the picture from the wall just drawn and every wall it finds
/// waits in `pending`, drawn dashed in blue: a double tap on it makes it a wall, a tap opens its menu to edit it or remove it.
/// The scan is also done in the background while the user draws, so `+` answers at once.
@MainActor @Observable
final class MapWallSuggestionModel {
    /// What `candidates` were found for.
    private(set) var request: MapWallSuggestionRequest?
    /// The walls the last scan found, nearest first.
    private(set) var candidates: [[CGPoint]] = []
    private(set) var isSearching = false
    /// Set while `+` waits for a scan and adds what it finds, so a second tap does not start another.
    var isAdding = false
    /// The walls found for `+` that the user has not confirmed or removed yet. Each is made like the entry it becomes, with
    /// the id it keeps.
    private(set) var pending: [MapEntryModel] = []
    /// The type of the pending walls, doors or windows. They show only while the editor draws that type.
    private(set) var pendingType: MapRoomType = .wall
    /// The pending wall whose menu is open.
    private(set) var selectedId: UUID?
    /// Where on the canvas the user tapped the selected wall: the menu points there.
    private(set) var selectionAnchor: CGPoint = .zero

    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var searchedRequest: MapWallSuggestionRequest?
    /// The outlines of the suggestions the user removed or deleted, so the same ones do not come back.
    @ObservationIgnored private var rejected: [(type: MapRoomType, outline: [CGPoint])] = []
    /// The suggested outline of every wall made from a suggestion.
    @ObservationIgnored private var adopted: [UUID: (type: MapRoomType, outline: [CGPoint])] = [:]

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

    /// The walls found for `request`, without the ones the user removed: waits for the search of it, which is started when it
    /// has not been.
    func suggestions(for request: MapWallSuggestionRequest, input: MapWallSearchInput) async -> [[CGPoint]] {
        search(request, input: input)
        await searchTask?.value
        guard self.request == request else { return [] }
        return candidates.filter { !isRejected($0, as: request.kind) }
    }

    /// The rooms the walls, doors and windows of `request` enclose, without the ones the user removed. They are not cached:
    /// they come from the user's own shapes, which are quick to read.
    func roomSuggestions(for request: MapRoomSuggestionRequest) async -> [[CGPoint]] {
        let rooms = await MapRoomSuggestionSearch.rooms(for: request)
        return rooms.filter { !isRejected($0, as: .room) }
    }

    /// Puts the walls, doors or windows (`type`) up for the user to confirm, in place of those still waiting.
    func showPending(_ outlines: [[CGPoint]], as type: MapRoomType) {
        pendingType = type
        pending = outlines.map { outline in
            var entry = MapEntryModel.empty
            entry.roomType = type
            // A wall, door or window is hidden from the room list and the players' fog; a room is not.
            if entry.isStructure { entry.displayState = DisplayStateMask.groupHidden.rawValue }
            entry.coordinates = outline
            return entry
        }
        selectedId = nil
    }

    /// The pending ones to show while the editor draws `type`: none when they are of another type.
    func pending(for type: MapRoomType) -> [MapEntryModel] {
        pendingType == type ? pending : []
    }

    /// The pending wall, door or window at `point` (canvas coordinates) within `tolerance`, or the pending room that holds
    /// it: the smallest, when rooms lie in one another.
    func pendingWallId(at point: CGPoint, tolerance: CGFloat) -> UUID? {
        guard pendingType == .room else { return MapStructureHitTest.structureId(at: point, in: pending, tolerance: tolerance) }
        return pending
            .filter { Self.contains(point, in: $0.coordinates) }
            .min { MapWallRaster.area(of: $0.coordinates) < MapWallRaster.area(of: $1.coordinates) }?
            .id
    }

    /// Opens the menu of a pending wall, which points at `anchor`.
    func select(_ id: UUID, at anchor: CGPoint) {
        guard pending.contains(where: { $0.id == id }) else { return }
        selectedId = id
        selectionAnchor = anchor
    }

    func clearSelection() {
        selectedId = nil
    }

    /// Takes a pending wall out of the waiting ones to make it a wall of the map. It is remembered as made from a suggestion:
    /// when the user deletes it, it is not suggested again.
    func take(_ id: UUID) -> MapEntryModel? {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return nil }
        let entry = pending.remove(at: index)
        adopted[entry.id] = (entry.roomType, entry.coordinates)
        if selectedId == id { selectedId = nil }
        return entry
    }

    /// The user removes a pending wall: it is not suggested again.
    func remove(_ id: UUID) {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return }
        let entry = pending.remove(at: index)
        rejected.append((entry.roomType, entry.coordinates))
        if selectedId == id { selectedId = nil }
    }

    /// Called when the user deletes a wall: one made from a suggestion is not suggested again.
    func noteDeleted(_ entryId: UUID) {
        guard let adoptedShape = adopted.removeValue(forKey: entryId) else { return }
        rejected.append(adoptedShape)
    }

    /// Forgets what was found and what waits, because the picture or its turn changed. What the user removed stays removed.
    func invalidate() {
        searchTask?.cancel()
        searchTask = nil
        searchedRequest = nil
        request = nil
        candidates = []
        isSearching = false
        pending = []
        selectedId = nil
    }

    /// Forgets everything, when another map is opened.
    func reset() {
        invalidate()
        rejected = []
        adopted = [:]
    }

    private func isRejected(_ outline: [CGPoint], as type: MapRoomType) -> Bool {
        let center = MapWallRaster.centroid(of: outline)
        return rejected.contains { rejection in
            rejection.type == type
                && (Self.contains(center, in: rejection.outline)
                    || Self.contains(MapWallRaster.centroid(of: rejection.outline), in: outline))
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

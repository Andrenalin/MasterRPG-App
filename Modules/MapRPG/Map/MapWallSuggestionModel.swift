// @copyright André Trettin

import CoreGraphics
import CoreRPG
import Foundation
import os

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
    /// The walls of the map. A door or window closes a wall: it has one at each end, two different ones. Empty for no such rule.
    var walls: [[CGPoint]] = []
    /// The rooms of the map. A door or window is never inside one.
    var rooms: [[CGPoint]] = []
}

/// What a wall, door or window that the user drew has besides its shape: what the scan copies to the shapes it finds.
struct MapWallSample: Equatable, Sendable {
    var kind: MapRoomType
    var textureId: UUID?
    /// The height of a wall, or the top of a door or window.
    var standingHeight: Double?
    /// The sill of a window.
    var standingBase: Double?

    /// The sample of `entry`, `nil` when it has no texture and no height.
    init?(of entry: MapEntryModel) {
        guard entry.textureId != nil || entry.standingHeight != nil || entry.standingBase != nil else { return nil }
        kind = entry.roomType
        textureId = entry.textureId
        standingHeight = entry.standingHeight
        standingBase = entry.standingBase
    }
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
    /// The doors among the structures: an area none touches is solid ground, a fill.
    var doors: [[CGPoint]] = []
    /// Whether the map has a fill already: then the ground around is not suggested as one again.
    var hasFill = false
}

/// What a room search found: the rooms, and the fills the players' fog needs, which are the areas no door leads into and the
/// ground around the rooms, as the generator lays it out.
struct MapRoomSuggestionResult: Equatable, Sendable {
    var rooms: [[CGPoint]] = []
    var fills: [[CGPoint]] = []
}

/// Finds the rooms that the walls, doors and windows of a request enclose, in canvas coordinates.
enum MapRoomSuggestionSearch {
    /// Runs off the caller's actor: it fills and measures a bitmap of the map.
    @concurrent
    static func search(for request: MapRoomSuggestionRequest) async -> MapRoomSuggestionResult {
        let areas = MapRoomSuggester.areas(
            structures: request.structures, doors: request.doors, rooms: request.rooms, canvasSize: request.canvasSize
        )
        var result = MapRoomSuggestionResult(rooms: areas.rooms, fills: areas.closed)
        // The ground that no room covers: only for a map with rooms, and when the map has no fill yet.
        if !request.hasFill, !(areas.rooms.isEmpty && request.rooms.isEmpty) {
            let covered = request.rooms + areas.rooms + areas.closed
            let canvas = request.canvasSize
            // The outlines of a picture are many and ragged, and the union of them is not cheap: a map where it takes too
            // long gets its rooms without the ground around, not a search that never ends.
            let surroundings = await withDeadline(surroundingsDeadline) {
                MapGeneratorSurroundings.coordinates(canvas: canvas, rooms: covered)
            }
            if let surroundings, !surroundings.isEmpty { result.fills.append(surroundings) }
        }
        return result
    }

    /// How long the ground around the rooms may take.
    static let surroundingsDeadline = Duration.seconds(8)

    /// The result of `work`, or `nil` when it is not done after `deadline`. The work cannot be stopped: it runs on in the
    /// background and its result is dropped.
    private static func withDeadline<Value: Sendable>(
        _ deadline: Duration,
        _ work: @escaping @Sendable () -> Value
    ) async -> Value? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Value?, Never>) in
            let pending = OSAllocatedUnfairLock<CheckedContinuation<Value?, Never>?>(uncheckedState: continuation)
            @Sendable func finish(_ value: Value?) {
                pending.withLock { continuation in
                    continuation?.resume(returning: value)
                    continuation = nil
                }
            }
            Task.detached { finish(work()) }
            Task.detached {
                try? await Task.sleep(for: deadline)
                finish(nil)
            }
        }
    }
}

/// Finds the walls of a request in the map picture, in canvas coordinates.
enum MapWallSuggestionSearch {
    /// The thickness, in pixels, the drawn wall has in the bitmap the search reads: a thinner wall is too coarse to find, a
    /// thicker one only makes the search slower.
    static let targetThickness = 12.0
    static let longSideRange = 400...1200
    /// How many times the scan starts again from the farthest wall it found. A round finds every wall of the picture unless
    /// it hits `MapWallSuggester.maximumCandidates`, so a further round is only started after one that did.
    static let maximumRounds = 8
    /// The most walls, doors or windows one search returns. A picture that has more is mostly texture, cracks and furniture
    /// of the colour of the walls. The person watches them appear and can stop the scan, so this is only a safety net.
    static let maximumShapes = 500
    /// How long a search may take before it stops starting new rounds. A Debug build is about a hundred times slower than a
    /// Release build, and the person waits behind the dialog.
    static let timeBudget = Duration.seconds(20)
    /// How long the walls of one scan take to appear in the editor, one after the other, when there are enough of them.
    static let revealDuration = Duration.seconds(6)
    /// The shortest and the longest pause between two walls appearing: a few walls are not hurried, and a thousand are not
    /// dragged out.
    static let revealPause: ClosedRange<Duration> = .milliseconds(15)...(.milliseconds(150))

    /// The pause between two of `count` walls appearing one after the other.
    static func revealDelay(count: Int) -> Duration {
        guard count > 0 else { return revealPause.lowerBound }
        return min(max(revealDuration / count, revealPause.lowerBound), revealPause.upperBound)
    }

    /// Every wall that follows `request.seed`, as four corners each, in the order they were found: the nearest first, then
    /// on from where the last one ends, until a scan finds no more, `maximumShapes` are found, `budget` is spent or the search
    /// is cancelled. Doors and windows are found in one pass, nearest first. Runs off the caller's actor: it reads every pixel.
    /// Every round reads the colour and grain from the wall the user drew, never from a wall it found.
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

        let drawn = request.seed.map(space.bitmapPoint(fromCanvas:))
        var seed = drawn
        var covered = request.covered.map { $0.map(space.bitmapPoint(fromCanvas:)) }
        // The colour and grain of every pixel, which is the same in every round.
        let features = MapWallSuggester.features(of: bitmap)
        var found: [[CGPoint]] = []
        guard request.kind == .wall else {
            let byColor = MapWallSuggester.openings(in: bitmap, seed: seed, covered: covered, features: features).map(\.corners)
            let colored = byColor.map { $0.map(space.canvasPoint(fromBitmap:)) }
            guard !Task.isCancelled else { return colored }
            let painted = paleOpenings(for: request, in: input, canvasThickness: canvasThickness, canvasLongSide: canvasLongSide)
            var openings = Self.merged(colored, painted, near: request.seed)
            // A door or window closes a wall, between two walls, and is not in a room.
            if !request.walls.isEmpty {
                openings = MapOpeningPlacement.closing(openings, between: request.walls, notIn: request.rooms)
            }
            return openings.prefix(maximumShapes).map { $0 }
        }
        for _ in 0..<maximumRounds {
            let started = ContinuousClock.now
            let round = MapWallSuggester.candidates(in: bitmap, seed: seed, covered: covered, features: features, patternSeed: drawn)
            // The farthest wall is the last: the next round starts there, and still looks for the pattern of the drawn wall.
            guard let farthest = round.last else { break }
            found += round.map(\.corners)
            // A round that was not cut off at its limit found every wall there is. Another takes about as long as this one
            // did: it is not started when it would end after the deadline.
            let nextEnd = ContinuousClock.now.advanced(by: ContinuousClock.now - started)
            guard round.count >= MapWallSuggester.maximumCandidates, found.count < maximumShapes, nextEnd < deadline,
                  !Task.isCancelled else { break }
            covered.append(seed)
            covered += round.map(\.corners)
            seed = farthest.corners
        }
        return found.prefix(maximumShapes).map { $0.map(space.canvasPoint(fromBitmap:)) }
    }

    /// The longest side of the bitmap the search for painted doors and windows reads. Such a door is a few pixels thick: the
    /// bitmap of the other searches (`longSideRange`) is too coarse to tell its fill from its outlines.
    static let paleLongSideMaximum = 2400

    /// The doors or windows of `request` that are a bar of one fill between lines and walls (`MapWallSuggester.paleOpenings`),
    /// in canvas coordinates. They are looked for in a larger bitmap than the other searches use.
    private static func paleOpenings(
        for request: MapWallSuggestionRequest,
        in input: MapWallSearchInput,
        canvasThickness: Double,
        canvasLongSide: Double
    ) -> [[CGPoint]] {
        let wanted = Int((targetThickness * canvasLongSide / canvasThickness).rounded())
        let pixels = max(input.image.width, input.image.height)
        let longSide = min(max(wanted, longSideRange.upperBound), min(paleLongSideMaximum, pixels))
        guard let bitmap = MapWallBitmap(image: input.image, longSide: longSide) else { return [] }
        let space = MapWallBitmapSpace(
            canvasSize: input.canvasSize,
            imageSize: input.imageSize,
            degrees: input.degrees,
            bitmapSize: CGSize(width: bitmap.width, height: bitmap.height)
        )
        guard space.isValid else { return [] }
        let seed = request.seed.map(space.bitmapPoint(fromCanvas:))
        let covered = request.covered.map { $0.map(space.bitmapPoint(fromCanvas:)) }
        return MapWallSuggester.paleOpenings(in: bitmap, seed: seed, covered: covered)
            .map { $0.corners.map(space.canvasPoint(fromBitmap:)) }
    }

    /// `first` and `second`, nearest to `origin` first, without a shape of `second` whose middle lies in one of `first`.
    private static func merged(_ first: [[CGPoint]], _ second: [[CGPoint]], near origin: [CGPoint]) -> [[CGPoint]] {
        let target = MapWallRaster.centroid(of: origin)
        func distance(_ outline: [CGPoint]) -> Double {
            let center = MapWallRaster.centroid(of: outline)
            return hypot(center.x - target.x, center.y - target.y)
        }
        let extra = second.filter { outline in
            let center = MapWallRaster.centroid(of: outline)
            return !first.contains { shape in
                let path = CGMutablePath()
                path.addLines(between: shape)
                path.closeSubpath()
                return path.contains(center)
            }
        }
        return (first + extra).sorted { distance($0) < distance($1) }
    }
}

/// Where a scan the Scan button started is.
enum MapWallScanPhase: Equatable, Sendable {
    /// Looking in the map picture, or at the walls of the map for rooms.
    case searching
    /// Putting what was found up, one after the other.
    case revealing
    /// Everything found is up; the dialog waits for the user to close it.
    case finished
}

/// The scan the dialog tells about.
struct MapWallScan: Equatable, Sendable {
    /// What is scanned for: `.wall`, `.door`, `.window` or `.room`.
    var type: MapRoomType
    var phase: MapWallScanPhase
    /// How many walls, doors, windows or rooms the scan has put up so far.
    var found: Int
}

/// The walls the editor finds in the map picture. The Scan button scans the picture from the wall just drawn and every wall it
/// finds waits in `pending`, drawn dashed in blue: a double tap on it makes it a wall, a tap opens its menu to edit it or remove
/// it. The scan is also done in the background while the user draws, so the Scan button answers at once.
@MainActor @Observable
final class MapWallSuggestionModel {
    /// What `candidates` were found for.
    private(set) var request: MapWallSuggestionRequest?
    /// The walls the last scan found, nearest first.
    private(set) var candidates: [[CGPoint]] = []
    private(set) var isSearching = false
    /// The scan the Scan button started, `nil` while the editor shows no scan dialog.
    private(set) var scan: MapWallScan?
    /// Whether the scan is still looking or still putting what it found up. The Scan button waits meanwhile, so a second
    /// tap does not start another.
    var isScanning: Bool {
        guard let phase = scan?.phase else { return false }
        return phase != .finished
    }
    /// Counts the scans, so a scan that was stopped, and finds its answer late, can tell that it is no longer the one.
    private(set) var scanId = 0
    /// The task of the running scan, which `endScan()` cancels.
    @ObservationIgnored var scanTask: Task<Void, Never>?
    /// Whether a scan puts its walls up one after the other, with a pause. Off in tests, which only look at what is found.
    @ObservationIgnored var pacesReveal = true
    /// The pause between two walls of a paced reveal. A test holds the reveal here instead of racing it.
    @ObservationIgnored var revealWait: @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    /// Whether what a scan found becomes walls, doors, windows or rooms of the map when the scan ends or is stopped, instead of
    /// waiting for the user to confirm each. Off in tests of the confirming.
    @ObservationIgnored var takesOverFound = true
    /// The texture and heights of the shape the scan looks for, which the walls, doors or windows it finds take over. `nil` when
    /// that shape has none of them.
    @ObservationIgnored var sample: MapWallSample?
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
    func roomSuggestions(for request: MapRoomSuggestionRequest) async -> MapRoomSuggestionResult {
        let result = await MapRoomSuggestionSearch.search(for: request)
        return MapRoomSuggestionResult(
            rooms: result.rooms.filter { !isRejected($0, as: .room) },
            fills: result.fills.filter { !isRejected($0, as: .fill) }
        )
    }

    /// Puts fills up as well, after the rooms: what the room search found that no room covers. Each waits to be confirmed like a
    /// room.
    func appendPendingFills(_ outlines: [[CGPoint]]) {
        for outline in outlines {
            pending.append(pendingEntry(outline, as: .fill))
            scan?.found += 1
        }
    }

    /// Puts the walls, doors or windows (`type`) up for the user to confirm, in place of those still waiting.
    func showPending(_ outlines: [[CGPoint]], as type: MapRoomType) {
        pendingType = type
        pending = outlines.map { pendingEntry($0, as: type) }
        selectedId = nil
    }

    /// Starts a scan for `type`: the dialog comes up. What waits from an earlier scan stays until the scan has something to put up.
    func beginScan(as type: MapRoomType) {
        // `scanTask` is the task that calls this, when the Scan button started it: only `endScan()` cancels it.
        scanId += 1
        scan = MapWallScan(type: type, phase: .searching, found: 0)
    }

    /// The scan has what it looked for and puts it up, one after the other. When it found something, that takes the place of
    /// what waited from an earlier scan, of any type; when it found nothing, what waited stays.
    func beginRevealing(replacingPending: Bool) {
        guard let type = scan?.type else { return }
        scan?.phase = .revealing
        if replacingPending { showPending([], as: type) }
    }

    /// Puts one more found wall, door, window or room up, after those already there.
    func appendPending(_ outline: [CGPoint]) {
        guard let type = scan?.type else { return }
        pending.append(pendingEntry(outline, as: type))
        scan?.found += 1
    }

    /// The scan has put up everything it found: the dialog stays, with its count, until the user closes it.
    func finishScan() {
        guard scan != nil else { return }
        scan?.phase = .finished
    }

    /// Closes the scan dialog and, when the scan still runs, stops it. What it put up so far stays.
    func endScan() {
        scanTask?.cancel()
        scanTask = nil
        scanId += 1
        scan = nil
    }

    /// Takes every pending wall, door, window or room out of the waiting ones, to make them part of the map. Each is remembered
    /// as made from a suggestion: when the user deletes it, it is not suggested again.
    func takeAll() -> [MapEntryModel] {
        let taken = pending
        for entry in taken { adopted[entry.id] = (entry.roomType, entry.coordinates) }
        pending = []
        selectedId = nil
        return taken
    }

    private func pendingEntry(_ outline: [CGPoint], as type: MapRoomType) -> MapEntryModel {
        var entry = MapEntryModel.empty
        entry.roomType = type
        // Like the shape the scan looked for: its texture and height, when it has them.
        if let sample, sample.kind == type {
            entry.textureId = sample.textureId
            entry.standingHeight = sample.standingHeight
            entry.standingBase = sample.standingBase
        }
        // A wall, door or window is hidden from the room list and the players' fog; a room is not.
        if entry.isStructure || entry.isFill { entry.displayState = DisplayStateMask.groupHidden.rawValue }
        entry.coordinates = outline
        return entry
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
        endScan()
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

// @copyright André Trettin

import CharacterRPG
import CoreGraphics
import CoreRPG
import Foundation

/// Shared monster-pin spawning and cascade-placement math. Previously
/// reimplemented independently in `EditController`, `MapEditController`, and
/// `MapEditorSession` — see CODE_AUDIT §9.3/§9.4. The cascade intentionally
/// advances both axes by the same step, so successive pins fan out
/// diagonally rather than stacking in a single horizontal row.
public enum MapPinPlacement {
    static let maximumMonstersPerDrop = 25

    private static let entryInsetFractionX: CGFloat = 0.25
    private static let entryInsetFractionY: CGFloat = 0.5
    private static let interPinGap: CGFloat = 5

    /// The inverse of `displayPins` for a write back: a pin stored without a location that is
    /// still shown at its display location keeps `.zero`, so the editor seeding pins with
    /// `displayPins` does not store the cascade on commit. A pin the user moved keeps its new
    /// location. See CODE_AUDIT_31 §5.21.
    @MainActor
    static func storedPins(_ shown: [MapPinModel], stored: [MapPinModel], in map: MapModel, pinScale: CGFloat) -> [MapPinModel] {
        let unplacedIds = Set(stored.lazy.filter { $0.location == .zero }.map(\.id))
        guard !unplacedIds.isEmpty else { return shown }
        let displayLocations = Dictionary(
            displayPins(stored, in: map, pinScale: pinScale).map { ($0.id, $0.location) },
            uniquingKeysWith: { first, _ in first }
        )
        return shown.map { pin in
            guard unplacedIds.contains(pin.id), displayLocations[pin.id] == pin.location else { return pin }
            var pin = pin
            pin.location = .zero
            return pin
        }
    }

    /// The pins as every map renderer shows them: a pin without a location (`.zero`) is cascaded
    /// into the map's first entry, the others stay where they are. Nothing is stored. The 2D
    /// canvas and the 3D table both draw their pins through this, so a pin added without a
    /// location appears in the same place in both.
    @MainActor
    public static func displayPins(_ pins: [MapPinModel], in map: MapModel, pinScale: CGFloat) -> [MapPinModel] {
        // The same room the player pins are stored in, the image center without one.
        // See CODE_AUDIT_29 §5.15.
        guard let entry = defaultRoom(in: map) else {
            return centered(pins: pins, in: CGSize(width: map.width, height: map.height), pinScale: pinScale)
        }
        return cascade(pins: pins, in: entry, pinScale: pinScale)
    }

    /// The room an unplaced pin belongs to: a room the players can see wins, then a room with an
    /// area over a hex cell, then any room with an area. `nil` when no room has an area. The
    /// display, the player placement and the battle start all use it. See CODE_AUDIT_29 §5.15.
    @MainActor
    public static func defaultRoom(in map: MapModel) -> MapEntryModel? {
        defaultRoom(in: map.entries)
    }

    /// `defaultRoom(in:)` for the rooms alone, so the pin visibility and room rules use the room
    /// the pin is drawn in, not the first entry. See CODE_AUDIT_30 §5.3.
    public static func defaultRoom(in entries: [MapEntryModel]) -> MapEntryModel? {
        entries.first { $0.isShown && $0.isRoom && !$0.coordinates.isEmpty }
            ?? entries.first { $0.isShown && !$0.isStructure && !$0.isFill && !$0.coordinates.isEmpty }
            ?? entries.first { $0.isRoom && !$0.coordinates.isEmpty }
            ?? entries.first { !$0.isStructure && !$0.isFill && !$0.coordinates.isEmpty }
    }

    @MainActor
    static func spawnPins(
        monsters: [ItemRowModel],
        count: Int,
        location: CGPoint?,
        characterRoot: CharacterRootModel
    ) -> [MapPinModel] {
        let pinCount = min(max(1, count), maximumMonstersPerDrop)
        var pins: [MapPinModel] = []
        for _ in 0..<pinCount {
            pins.append(contentsOf: monsters.map { monster in
                MapPinModel(
                    id: UUID(),
                    name: characterRoot.linkControllable.name(for: monster.itemId),
                    color: .random,
                    photoId: characterRoot.valueGameControllable.imageIds(for: monster.itemId).randomElement(),
                    characterId: monster.itemId,
                    location: location ?? .zero,
                    size: .normal,
                    isShown: true
                )
            })
        }
        return pins
    }

    /// Lays several pins dropped together side by side in a row centered on `location`; they all
    /// landed on the drop point, one on top of the other. A single pin stays where it was
    /// dropped. See CODE_AUDIT_31 §5.49.
    static func spread(_ pins: [MapPinModel], around location: CGPoint, pinScale: CGFloat) -> [MapPinModel] {
        guard pins.count > 1 else { return pins }
        let steps = pins.map { $0.size.size.width * pinScale + interPinGap }
        let rowWidth = steps.dropLast().reduce(0, +)
        var x = location.x - rowWidth / 2
        return zip(pins, steps).map { pin, step in
            var placed = pin
            placed.location = CGPoint(x: x, y: location.y)
            x += step
            return placed
        }
    }

    /// One pin per photo, showing that photo. Unlike a monster pin it is linked to no character:
    /// `characterId` stays `nil`.
    static func spawnPhotoPins(
        photos: [(photoId: UUID, name: String)],
        location: CGPoint?
    ) -> [MapPinModel] {
        photos.prefix(maximumMonstersPerDrop).map { photo in
            MapPinModel(
                id: UUID(),
                name: photo.name,
                color: .random,
                photoId: photo.photoId,
                characterId: nil,
                location: location ?? .zero,
                size: .normal,
                isShown: true
            )
        }
    }

    /// Cascades unpositioned pins (`location == .zero`) diagonally, starting
    /// near the entry's left-center, each offset from the previous pin by its
    /// own width (scaled) plus `interPinGap` on both axes. Already-positioned
    /// pins pass through unchanged.
    ///
    /// A spot that another pin of `occupied` (or an earlier pin of this call) already stands on
    /// is skipped, and a diagonal that would leave the entry starts again one step further
    /// right, so many pins stay inside the room. When the room has no free spot left a pin takes
    /// the last candidate rather than being dropped.
    @MainActor
    /// The pins placed into the room `entryId` of `model`, around the pins already standing on
    /// the map: without them every added pin landed on the first one. See CODE_AUDIT_30 §5.43.
    static func cascade(pins: [MapPinModel], into entryId: UUID, of model: MapModel) -> [MapPinModel] {
        let occupied = model.mapPins.map(\.location).filter { $0 != .zero }
        return cascade(pins: pins, in: model[entryId], pinScale: model.pinScale, occupied: occupied)
    }

    static func cascade(
        pins: [MapPinModel],
        in entry: MapEntryModel,
        pinScale: CGFloat,
        occupied: [CGPoint] = []
    ) -> [MapPinModel] {
        let start = CGPoint(
            x: entry.xOffset + entry.size.width * entryInsetFractionX,
            y: entry.yOffset + entry.size.height * entryInsetFractionY
        )
        let bounds = CGRect(origin: CGPoint(x: entry.xOffset, y: entry.yOffset), size: entry.size)
        var cursor = start
        var lane = 0
        var taken = occupied
        return pins.map { pin in
            var updated = pin
            guard updated.location == .zero else { return updated }
            let step = updated.size.size.width * pinScale + interPinGap
            let inner = bounds.insetBy(dx: step / 2, dy: step / 2)
            // A room too small for two pins cannot hold a bounded cascade: fan out as before.
            let staysInRoom = inner.contains(start) && inner.contains(CGPoint(x: start.x + step, y: start.y + step))
            var attempts = 0
            while attempts < maximumPlacementAttempts,
                  isOccupied(cursor, by: taken, step: step) || (staysInRoom && !inner.contains(cursor)) {
                attempts += 1
                var next = CGPoint(x: cursor.x + step, y: cursor.y + step)
                if staysInRoom, !inner.contains(next) {
                    // The diagonal left the room: the next one starts at the top, one step further right.
                    lane += 1
                    next = CGPoint(x: inner.minX + CGFloat(lane) * step, y: inner.minY)
                    // The room is full: the pin takes the last candidate instead of being dropped.
                    if next.x > inner.maxX { break }
                }
                cursor = next
            }
            updated.location = cursor
            taken.append(cursor)
            cursor = CGPoint(x: cursor.x + step, y: cursor.y + step)
            return updated
        }
    }

    /// A spot for every pin around the middle of `bounds`, in rows along its longer side. All stay inside, closer together
    /// than they are wide where the room is too small for them, as on narrow stairs.
    static func gathered(_ pins: [MapPinModel], in bounds: CGRect, pinScale: CGFloat) -> [CGPoint] {
        guard let widest = pins.map({ $0.size.size.width }).max() else { return [] }
        let step = widest * pinScale + interPinGap
        let isWide = bounds.width >= bounds.height
        let long = max(bounds.width, bounds.height)
        let short = min(bounds.width, bounds.height)
        let perRow = max(1, min(pins.count, Int(long / step)))
        let rows = (pins.count + perRow - 1) / perRow
        let alongStep = min(step, long / CGFloat(perRow))
        let acrossStep = min(step, short / CGFloat(rows))
        return pins.indices.map { index in
            let row = index / perRow
            let inRow = min(perRow, pins.count - row * perRow)
            let along = (CGFloat(index % perRow) - CGFloat(inRow - 1) / 2) * alongStep
            let across = (CGFloat(row) - CGFloat(rows - 1) / 2) * acrossStep
            return CGPoint(x: bounds.midX + (isWide ? along : across), y: bounds.midY + (isWide ? across : along))
        }
    }

    /// Places unpositioned pins (`location == .zero`) as a diagonal group around the center of a
    /// canvas, for a map without a room to put them in. Pins that already stand somewhere pass
    /// through unchanged; a spot another pin occupies is skipped like in `cascade`.
    static func centered(
        pins: [MapPinModel],
        in canvas: CGSize,
        pinScale: CGFloat,
        occupied: [CGPoint] = []
    ) -> [MapPinModel] {
        let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
        let unpositioned = pins.filter { $0.location == .zero }
        guard !unpositioned.isEmpty else { return pins }
        let steps = unpositioned.map { $0.size.size.width * pinScale + interPinGap }
        // The group is centered by its total diagonal extent.
        let extent = steps.dropLast().reduce(0, +)
        var cursor = CGPoint(x: center.x - extent / 2, y: center.y - extent / 2)
        var taken = occupied
        return pins.map { pin in
            var updated = pin
            guard updated.location == .zero else { return updated }
            let step = updated.size.size.width * pinScale + interPinGap
            var attempts = 0
            while attempts < maximumPlacementAttempts, isOccupied(cursor, by: taken, step: step) {
                attempts += 1
                cursor = CGPoint(x: cursor.x + step, y: cursor.y + step)
            }
            updated.location = cursor
            taken.append(cursor)
            cursor = CGPoint(x: cursor.x + step, y: cursor.y + step)
            return updated
        }
    }

    private static let maximumPlacementAttempts = 400

    private static func isOccupied(_ point: CGPoint, by taken: [CGPoint], step: CGFloat) -> Bool {
        taken.contains { abs($0.x - point.x) < step * 0.75 && abs($0.y - point.y) < step * 0.75 }
    }
}
